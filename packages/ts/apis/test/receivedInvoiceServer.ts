import type { IncomingHttpHeaders, ServerResponse } from "node:http";
import { createServer, type Server } from "node:https";
import type { AddressInfo } from "node:net";
import type { TLSSocket, TlsOptions } from "node:tls";
import { inspect } from "node:util";
import type { BrasilInterfaceApiError } from "../src/errors.js";
import { issue } from "./certificates.js";
import { companyRootPem, type Failure, SECRETS, serverRoot } from "./receivedInvoiceCases.js";

interface Seen {
  readonly method: string | undefined;
  readonly path: string | undefined;
  readonly headers: IncomingHttpHeaders;
  readonly body: string;
  readonly client: string | undefined;
}

interface Reply {
  status?: number;
  body?: string;
  headers?: Record<string, string>;
  /** Writes the whole reply itself. */
  stream?: (res: ServerResponse) => void;
}

/** An HTTPS server on 127.0.0.1 that takes only certificates of the invented company root. */
export class FakeServer {
  seen: Seen[] = [];
  reply: Reply = {};
  readonly #server: Server;

  /** The host is the name in its certificate. It always listens on 127.0.0.1. */
  constructor(host = "127.0.0.1", tls: TlsOptions = {}) {
    const own = issue(host, "server", serverRoot);
    this.#server = createServer(
      {
        key: own.keyPem,
        cert: own.certPem,
        ca: companyRootPem,
        requestCert: true,
        rejectUnauthorized: true,
        ...tls,
      },
      (req, res) => {
        const parts: Buffer[] = [];
        req.on("data", (part: Buffer) => parts.push(part));
        req.on("end", () => {
          const peer = (req.socket as TLSSocket).getPeerCertificate();
          this.seen.push({
            method: req.method,
            path: req.url,
            headers: req.headers,
            body: Buffer.concat(parts).toString(),
            client: peer.subject?.CN as string | undefined,
          });
          const { status = 200, body = "", headers = {}, stream } = this.reply;
          if (stream !== undefined) {
            stream(res);
            return;
          }
          res.writeHead(status, headers);
          res.end(body);
        });
      },
    );
  }

  get baseUrl(): string {
    return `https://127.0.0.1:${(this.#server.address() as AddressInfo).port}/`;
  }

  async start(): Promise<void> {
    await new Promise<void>((resolve) => {
      this.#server.listen(0, "127.0.0.1", resolve);
    });
  }

  stop(): void {
    this.#server.closeAllConnections();
    this.#server.close();
  }
}

/** Raises when something secret is in the error, or it has a cause (R10). */
function checkSecrets(error: BrasilInterfaceApiError): void {
  const shown = inspect(error, { depth: 9, showHidden: true }) + JSON.stringify(error);
  if (SECRETS.some((secret) => shown.includes(secret)) || error.cause !== undefined) {
    throw new Error("the error shows a secret or has a cause");
  }
}

/** What the error has of each name in `wanted`: the same object, when it is the one the case wants. */
function errorAs(error: BrasilInterfaceApiError, wanted: Failure): object {
  const { says, saysNot, ...fields } = wanted;
  const own = Object.keys(fields).map((name) => [name, error[name as "kind"]]);
  return {
    ...Object.fromEntries(own),
    ...(says && { says: says.filter((text) => error.message.includes(text)) }),
    ...(saysNot && { saysNot: saysNot.filter((text) => !error.message.includes(text)) }),
  };
}

/** What a call gives, in the shape of `expect` in the shared cases. */
export async function outcome(
  run: () => Promise<unknown>,
  wanted: Failure = { kind: "none", field: null },
): Promise<object> {
  try {
    return { returns: await run() };
  } catch (caught) {
    const error = caught as BrasilInterfaceApiError;
    checkSecrets(error);
    return { error: errorAs(error, wanted) };
  }
}

/** Kind, rule and field of the error. */
export async function failure(run: () => Promise<unknown>): Promise<unknown[]> {
  try {
    await run();
  } catch (caught) {
    const error = caught as BrasilInterfaceApiError;
    checkSecrets(error);
    return [error.kind, error.rule, error.field];
  }
  throw new Error("no error was raised");
}
