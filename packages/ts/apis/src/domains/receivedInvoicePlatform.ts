/** All that `receivedInvoice` takes from Node.js itself: keys, TLS and gzip. */

import { createPrivateKey, X509Certificate } from "node:crypto";
import { createSecureContext, type SecureContext } from "node:tls";
import { gunzipSync } from "node:zlib";
import { Agent, fetch as fetchWith } from "undici";
import { badArgument } from "../errors.js";
import { MEBIBYTE } from "../http.js";

const RULE = "receivedInvoice.R2";
/** The most bytes of one document after gzip (receivedInvoice.R4). */
const MAX_DOCUMENT = MEBIBYTE;

/** The value `read` gives, or `invalid_argument`. The error of Node.js is dropped: it may quote the text (receivedInvoice.R10). */
function readOr<T>(
  { fn, field, rule }: { fn: string; field: string; rule: string },
  what: string,
  read: () => T,
): T {
  try {
    return read();
  } catch {
    throw badArgument(fn, field, rule, `${field} ${what}`);
  }
}

/** The TLS of the company: its certificate, its key and, for the fake server, the only root it trusts. */
export function tlsOf(
  fn: string,
  certificatePem: string,
  privateKeyPem: string,
  serverCaPem?: string,
): SecureContext {
  if (serverCaPem !== undefined) {
    readOr(
      { fn, field: "serverCaPem", rule: "receivedInvoice.R1" },
      "must be a certificate in PEM",
      () => new X509Certificate(textOf(serverCaPem)),
    );
  }
  const certificate = readOr(
    { fn, field: "certificatePem", rule: RULE },
    "must be a certificate in PEM",
    () => new X509Certificate(textOf(certificatePem)),
  );
  const key = readOr(
    { fn, field: "privateKeyPem", rule: RULE },
    "must be a key in PEM, not encrypted",
    () => createPrivateKey(textOf(privateKeyPem)),
  );
  if (!certificate.checkPrivateKey(key)) {
    throw badArgument(fn, "privateKeyPem", RULE, "privateKeyPem is not the key of certificatePem");
  }
  // Also reads the intermediate certificates.
  return readOr({ fn, field: "certificatePem", rule: RULE }, "is refused by the TLS", () =>
    createSecureContext({
      cert: certificatePem,
      key: privateKeyPem,
      ...(serverCaPem !== undefined && { ca: serverCaPem }),
    }),
  );
}

/** PEM is text. Node.js would also take DER bytes and key objects. */
function textOf(value: unknown): string {
  if (typeof value !== "string") {
    throw new TypeError("not text");
  }
  return value;
}

/** Runs `use` with a `fetch` that shows the certificate, then closes its connection. */
export async function withTls<T>(
  secureContext: SecureContext,
  use: (send: typeof fetch) => Promise<T>,
): Promise<T> {
  const dispatcher = new Agent({
    // The explicit true wins over NODE_TLS_REJECT_UNAUTHORIZED=0. The time limit is the one of the request.
    connect: { secureContext, rejectUnauthorized: true, timeout: 0 },
  });
  try {
    return await use(((url: string, init: object) =>
      fetchWith(url, { ...init, dispatcher })) as unknown as typeof fetch);
  } finally {
    await dispatcher.destroy();
  }
}

/** The bytes inside a gzip. Throws for bad gzip, and stops at the limit, before a gzip bomb fills the memory. */
export function gunzip(bytes: Buffer): Buffer {
  // The types do not know what `info` changes: the result also says how many bytes were read.
  const { buffer, engine } = gunzipSync(bytes, {
    maxOutputLength: MAX_DOCUMENT,
    info: true,
  }) as unknown as { buffer: Buffer; engine: { bytesWritten: number } };
  // Node.js itself refuses other bytes after the end, but skips all that follows a zero (receivedInvoice.R8).
  if (engine.bytesWritten !== bytes.length) {
    throw new RangeError("bytes after the end");
  }
  return buffer;
}
