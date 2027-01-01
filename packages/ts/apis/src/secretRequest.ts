import { Agent as LocalAgent, request as localRequest } from "node:http";
import { Agent, request as secureRequest } from "node:https";
import { pipeline, type Transform } from "node:stream";
import {
  constants,
  createBrotliDecompress,
  createGunzip,
  createInflate,
  createInflateRaw,
} from "node:zlib";

type Part = { done?: false | undefined; value: Uint8Array } | { done: true };

/** What `request` in `http.ts` uses of the reply to a `fetch`. */
export interface Answer {
  readonly status: number;
  readonly headers: { get: (name: string) => string | null };
  readonly body: {
    cancel: () => unknown;
    getReader: () => { read: () => Promise<Part>; cancel: () => unknown };
  } | null;
}

export interface Sent {
  readonly method?: string;
  readonly headers: Record<string, string>;
  readonly body?: string;
  readonly signal: AbortSignal;
}

/** The fake server of govbr.R1, the only one without TLS: `https.request` refuses any other `http:` address. */
const LOCAL = "http://127.0.0.1:";
const LOCAL_AGENT = new LocalAgent();
/** The explicit true wins over NODE_TLS_REJECT_UNAUTHORIZED=0. */
const SECURE_AGENT = new Agent({ rejectUnauthorized: true });

/** As `fetch`, takes a compressed body with no end: a body that was cut fails by its length. */
const NO_END = { finishFlush: constants.Z_SYNC_FLUSH };
const BROTLI_NO_END = { finishFlush: constants.BROTLI_OPERATION_FLUSH };
type Decoder = (start: Uint8Array) => Transform;
/** The decoder of each `Content-Encoding`. Some servers send `deflate` with no zlib header. */
const DECODERS = new Map<string, Decoder>([
  ["gzip", () => createGunzip(NO_END)],
  ["x-gzip", () => createGunzip(NO_END)],
  ["br", () => createBrotliDecompress(BROTLI_NO_END)],
  [
    "deflate",
    ([start = 0]) => (start % 16 === 8 ? createInflate(NO_END) : createInflateRaw(NO_END)),
  ],
]);

async function* decoded(
  body: AsyncIterable<Uint8Array>,
  decoder: Decoder,
): AsyncGenerator<Uint8Array> {
  const parts = body[Symbol.asyncIterator]();
  const first = await parts.next();
  if (first.done) {
    return;
  }
  async function* whole(): AsyncGenerator<Uint8Array> {
    yield first.value;
    yield* { [Symbol.asyncIterator]: () => parts };
  }
  // The loop of the reader gets the error, so the callback has nothing to do.
  yield* pipeline(whole, decoder(first.value), () => undefined);
}

/** The most codings a reply may have, as in `fetch`: each one is a decoder in memory. */
const MAX_CODINGS = 5;

/** The body without its codings, the last one first. As in `fetch`, one that is not known leaves the body as it came. */
function plain(body: AsyncIterable<Uint8Array>, codings: string[]): AsyncIterable<Uint8Array> {
  const decoders = codings.map((coding) => DECODERS.get(coding.trim()));
  return decoders.includes(undefined)
    ? body
    : (decoders as Decoder[]).reduceRight<AsyncIterable<Uint8Array>>(decoded, body);
}

/**
 * Sends a request that has a secret. Not with `fetch`: a program can change it for all its requests, with
 * `setGlobalDispatcher` or NODE_TLS_REJECT_UNAUTHORIZED, and the secret would go to a server that nobody checked
 * (govbr.R5). As `fetch` with `redirect: "manual"`, it follows no redirect and decodes the body.
 */
export function sendSecret(url: string, { body, headers, ...init }: Sent): Promise<Answer> {
  const local = url.startsWith(LOCAL);
  const send = local ? localRequest : secureRequest;
  const options = {
    ...init,
    agent: local ? LOCAL_AGENT : SECURE_AGENT,
    headers: { "accept-encoding": "gzip, deflate, br", ...headers },
  };
  return new Promise((resolve, reject) => {
    send(url, options, (reply) => {
      const codings = (reply.headers["content-encoding"] ?? "").toLowerCase().split(",");
      if (codings.length > MAX_CODINGS) {
        reply.destroy();
        reject(new Error("too many codings"));
        return;
      }
      const parts = plain(reply, codings)[Symbol.asyncIterator]();
      resolve({
        status: reply.statusCode as number,
        // Not `headers`: that one drops the second Retry-After, and two give no wait (DEC-343).
        headers: { get: (name) => reply.headersDistinct[name]?.join(", ") ?? null },
        body: {
          cancel: () => reply.destroy(),
          getReader: () => ({
            read: async () => {
              const part = await parts.next();
              // With no length, a body that the timeout cut looks like one that ended.
              init.signal.throwIfAborted();
              return part;
            },
            cancel: () => reply.destroy(),
          }),
        },
      });
    })
      .on("error", reject)
      // A 101 closes the connection with no reply and no error.
      .on("close", () => reject(new Error("closed")))
      .end(body);
  });
}

export type SendSecret = typeof sendSecret;
