/** All that `receivedInvoice` takes from Node.js itself: keys, TLS and gzip. */

import { createPrivateKey, type KeyObject, X509Certificate } from "node:crypto";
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

/** Refuses a root of the fake server that is not a certificate (receivedInvoice.R1). */
export function checkServerCa(fn: string, serverCaPem: string): void {
  readOr(
    { fn, field: "serverCaPem", rule: "receivedInvoice.R1" },
    "must be a certificate in PEM",
    () => new X509Certificate(textOf(serverCaPem)),
  );
}

/** The first certificate, the one of the company. The TLS reads the others too, so a bad one is refused here. */
export function certificateOf(fn: string, certificatePem: string): X509Certificate {
  return readOr(
    { fn, field: "certificatePem", rule: RULE },
    "must be certificates in PEM that the TLS takes",
    () => {
      const certificate = new X509Certificate(textOf(certificatePem));
      createSecureContext({ cert: certificatePem });
      return certificate;
    },
  );
}

export function privateKeyOf(fn: string, privateKeyPem: string): KeyObject {
  return readOr(
    { fn, field: "privateKeyPem", rule: RULE },
    "must be a key in PEM, not encrypted",
    () => createPrivateKey(textOf(privateKeyPem)),
  );
}

/** The TLS of the company: its certificates, its key and, for the fake server, the only root it trusts. */
export function tlsOf(
  fn: string,
  pair: { certificate: X509Certificate; key: KeyObject },
  pem: { cert: string; key: string; ca: string | undefined },
): SecureContext {
  return readOr(
    { fn, field: "privateKeyPem", rule: RULE },
    "is not the key of certificatePem",
    () => {
      if (!pair.certificate.checkPrivateKey(pair.key)) {
        throw new TypeError("another key");
      }
      return createSecureContext(pem);
    },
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
