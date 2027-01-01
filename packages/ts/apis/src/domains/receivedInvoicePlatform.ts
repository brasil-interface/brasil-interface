/** All that `receivedInvoice` takes from Node.js itself: keys, TLS and gzip. */

import { createPrivateKey, type KeyObject, sign, verify, X509Certificate } from "node:crypto";
import { createSecureContext, type SecureContext } from "node:tls";
import { gunzipSync } from "node:zlib";
import { Agent, fetch as fetchWith } from "undici";
import { badArgument } from "../errors.js";
import { MEBIBYTE } from "../http.js";

const RULE = "receivedInvoice.R2";
/** What the key signs, to see that it is the one of the certificate. */
const PROBE = Buffer.alloc(32);
/** The most bytes of one document after gzip (receivedInvoice.R4). */
const MAX_DOCUMENT = MEBIBYTE;

/** A block of PEM, from its BEGIN to its own END, with no other BEGIN between them. */
const BLOCK =
  /-----BEGIN (?<label>[A-Z0-9 ]+)-----(?:(?!-----BEGIN ).)*?-----END \k<label>-----/gsu;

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
    () => firstOf(serverCaPem),
  );
}

/** The public key in the first certificate, the one of the company. */
export function publicKeyOf(fn: string, certificatePem: string): KeyObject {
  return readOr(
    { fn, field: "certificatePem", rule: RULE },
    "must be certificates in PEM",
    () => firstOf(certificatePem).publicKey,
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
  pair: { publicKey: KeyObject; key: KeyObject },
  pem: { cert: string; key: string; ca: string | undefined },
): SecureContext {
  readOr(
    { fn, field: "privateKeyPem", rule: RULE },
    "is not the key of certificatePem, or is damaged",
    () => {
      // Not checkPrivateKey: that one reads only the public part of the key.
      if (!verify(null, PROBE, pair.publicKey, sign(null, PROBE, pair.key))) {
        throw new TypeError("another key");
      }
    },
  );
  // The two are a pair, so what the TLS can still refuse is the certificate, as one too weak.
  return readOr(
    { fn, field: "certificatePem", rule: RULE },
    "has a certificate that the TLS refuses",
    () =>
      createSecureContext({
        ...pem,
        // Whatever the settings of the machine allow (receivedInvoice.R1).
        minVersion: "TLSv1.2",
      }),
  );
}

/** The first certificate, after a look at them all: Node.js skips a bad one after a good one. */
function firstOf(pem: unknown): X509Certificate {
  const text = textOf(pem);
  const certificates = [...text.matchAll(BLOCK)]
    .filter(([, label]) => label?.endsWith("CERTIFICATE"))
    .map(([block]) => new X509Certificate(block));
  return certificates[0] ?? new X509Certificate(text);
}

/** PEM is text. Node.js would also take DER bytes and key objects, and skip a block with no end. */
function textOf(value: unknown): string {
  if (typeof value !== "string") {
    throw new TypeError("not text");
  }
  if (value.replace(BLOCK, " ").includes("-----BEGIN ")) {
    throw new TypeError("a block with no end");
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
