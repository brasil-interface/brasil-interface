import { generateKeyPairSync, type KeyObject, sign } from "node:crypto";

// Every key and certificate is made here, new in each run, for invented companies. None is ever saved.

/** A certificate, its key, and what it needs to sign another one. */
export interface Issued {
  readonly name: string;
  readonly certPem: string;
  readonly keyPem: string;
  readonly key: KeyObject;
}

/** One DER value: tag, length, content. */
function der(tag: number, ...parts: readonly Buffer[]): Buffer {
  const body = Buffer.concat(parts);
  const size = body.length;
  const length = size < 128 ? [size] : [0x82, Math.floor(size / 256), size % 256];
  return Buffer.concat([Buffer.from([tag, ...length]), body]);
}

function hex(text: string): Buffer {
  return Buffer.from(text, "hex");
}

const SEQUENCE = 0x30;
const OCTETS = 0x04;
const OID = 0x06;
const TRUE = hex("0101ff");
const ECDSA_SHA256 = der(SEQUENCE, der(OID, hex("2a8648ce3d040302")));
const CA_ONLY = der(SEQUENCE, der(OID, hex("551d13")), TRUE, der(OCTETS, der(SEQUENCE, TRUE)));
/** The subject alternative name 127.0.0.1. */
const LOCAL_HOST = der(
  SEQUENCE,
  der(OID, hex("551d11")),
  der(OCTETS, der(SEQUENCE, der(0x87, Buffer.from([127, 0, 0, 1])))),
);

function named(name: string): Buffer {
  const text = der(0x0c, Buffer.from(name));
  return der(SEQUENCE, der(0x31, der(SEQUENCE, der(OID, hex("550403")), text)));
}

let serial = 0;

/** A P-256 certificate from `issuer`, or a self-signed one. */
export function issue(name: string, use: "ca" | "server" | "client", issuer?: Issued): Issued {
  const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  serial += 1;
  const extension = { ca: [CA_ONLY], server: [LOCAL_HOST], client: [] }[use];
  const content = der(
    SEQUENCE,
    der(0xa0, der(0x02, Buffer.from([2]))),
    der(0x02, Buffer.from([serial])),
    ECDSA_SHA256,
    named(issuer?.name ?? name),
    der(SEQUENCE, der(0x17, Buffer.from("250101000000Z")), der(0x17, Buffer.from("491231235959Z"))),
    named(name),
    publicKey.export({ type: "spki", format: "der" }),
    ...(extension.length > 0 ? [der(0xa3, der(SEQUENCE, ...extension))] : []),
  );
  const signature = sign("sha256", content, issuer?.key ?? privateKey);
  const bytes = der(SEQUENCE, content, ECDSA_SHA256, der(0x03, Buffer.from([0]), signature));
  const lines = bytes.toString("base64").match(/.{1,64}/gu) ?? [];
  return {
    name,
    certPem: ["-----BEGIN CERTIFICATE-----", ...lines, "-----END CERTIFICATE-----", ""].join("\n"),
    keyPem: privateKey.export({ type: "pkcs8", format: "pem" }).toString(),
    key: privateKey,
  };
}

/** The key of `issued`, encrypted. */
export function encryptedKey(issued: Issued): string {
  return issued.key
    .export({ type: "pkcs8", format: "pem", cipher: "aes-256-cbc", passphrase: "invented" })
    .toString();
}
