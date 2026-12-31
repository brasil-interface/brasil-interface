import { X509Certificate, webcrypto } from "node:crypto";
import * as asn1js from "asn1js";
import * as pkijs from "pkijs";
import { DEFAULT_ROOTS_PEM } from "./roots.js";

pkijs.setEngine(
  "node",
  new pkijs.CryptoEngine({
    name: "node",
    crypto: webcrypto as unknown as Crypto,
    subtle: webcrypto.subtle as unknown as SubtleCrypto,
  }),
);

function toArrayBuffer(buf: Buffer): ArrayBuffer {
  return buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength) as ArrayBuffer;
}

export type CryptoErrorKind = "invalid_input" | "invalid_argument";

export class BrasilInterfaceCryptoError extends Error {
  readonly kind: CryptoErrorKind;
  readonly fn: string;
  readonly rule: string;
  readonly field?: string;

  constructor(kind: CryptoErrorKind, fn: string, message: string, rule: string, field?: string) {
    super(message);
    this.name = "BrasilInterfaceCryptoError";
    this.kind = kind;
    this.fn = fn;
    this.rule = rule;
    this.field = field;
  }
}

export type CertificatePurpose = "any" | "signing" | "clientAuth";

export interface IcpCertificateOptions {
  intermediatesPem?: string[];
  rootsPem?: string[];
  now?: string;
  purpose?: CertificatePurpose;
}

export interface IcpCertificateInfo {
  kind: "eCPF" | "eCNPJ" | "other";
  cpf: string | null;
  cnpj: string | null;
  subject: string;
  issuer: string;
  serialNumber: string;
  validFrom: string;
  validUntil: string;
  purposes: string[];
  chainValid: boolean;
  revocation: "not_checked";
  status: "chain_ok_revocation_unchecked" | "invalid";
  failureReason: string | null;
}

const OID_SAN = "2.5.29.17";
const OID_KU = "2.5.29.15";
const OID_EKU = "2.5.29.37";
const OID_CLIENT_AUTH = "1.3.6.1.5.5.7.3.2";
const OID_ICP_CPF = "2.16.76.1.3.1";
const OID_ICP_CNPJ = "2.16.76.1.3.3";
const OID_ICP_CPF_RESP = "2.16.76.1.3.4";
const WEAK_SIG_OIDS = new Set([
  "1.2.840.113549.1.1.2",
  "1.2.840.113549.1.1.4",
  "1.2.840.113549.1.1.5",
  "1.2.840.10040.4.3",
  "1.2.840.10045.4.1",
]);

/** icpCertificate.R3: the most CA certificates allowed between the certificate and the root. */
const MAX_CHAIN_CAS = 3;

/**
 * Issuer lookup for one pkijs validation. pkijs has no limit on the length of a path and no guard
 * against loops, so this hook counts the CAs. A certificate given back as its own issuer ends that
 * path; pkijs then drops it, because it has no trusted root.
 */
function limitedFindIssuer(): pkijs.FindIssuerCallback {
  const depths = new WeakMap<pkijs.Certificate, number>();
  const known = new Map<string, Promise<pkijs.Certificate[]>>();
  return async (certificate, engine, crypto) => {
    const key = Buffer.from(certificate.tbsView).toString("base64");
    const issuers = known.get(key) ?? engine.defaultFindIssuer(certificate, engine, crypto);
    known.set(key, issuers);
    const depth = depths.get(certificate) ?? 0;
    const next = (await issuers)
      .filter((c) => depth < MAX_CHAIN_CAS || engine.trustedCerts.includes(c))
      .map((c) => {
        if (engine.trustedCerts.includes(c)) return c;
        // A copy, because the same CA can be at another depth of another path.
        const copy = new pkijs.Certificate({ schema: c.toSchema() });
        depths.set(copy, depth + 1);
        return copy;
      });
    return next.length > 0 ? next : [certificate];
  };
}

export async function inspect(
  certPem: string,
  options: IcpCertificateOptions = {},
): Promise<IcpCertificateInfo> {
  const purpose = options.purpose ?? "any";
  if (purpose !== "any" && purpose !== "signing" && purpose !== "clientAuth") {
    throw new BrasilInterfaceCryptoError(
      "invalid_argument",
      "icpCertificate.inspect",
      "unsupported purpose",
      "icpCertificate.R5",
      "purpose",
    );
  }

  const checkDate = parseNow(options.now);
  const cert = parseCert(certPem);
  const pkiCert = pkijs.Certificate.fromBER(toArrayBuffer(cert.raw));
  const { kind, cpf, cnpj } = extractIcpHolder(pkiCert);
  const purposes = extractPurposes(pkiCert);
  const { chainValid, failureReason } = await verifyChain(
    cert,
    pkiCert,
    options.intermediatesPem ?? [],
    options.rootsPem,
    checkDate,
    purpose,
  );

  return {
    kind,
    cpf,
    cnpj,
    subject: cert.subject,
    issuer: cert.issuer,
    serialNumber: cert.serialNumber.toLowerCase(),
    validFrom: cert.validFromDate.toISOString().slice(0, 10),
    validUntil: cert.validToDate.toISOString().slice(0, 10),
    purposes,
    chainValid,
    revocation: "not_checked",
    status: chainValid ? "chain_ok_revocation_unchecked" : "invalid",
    failureReason,
  };
}

function parseNow(now?: string): Date {
  if (now === undefined) return new Date();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(now)) {
    throw new BrasilInterfaceCryptoError(
      "invalid_argument",
      "icpCertificate.inspect",
      "now must be YYYY-MM-DD",
      "C-SIG-10",
      "now",
    );
  }
  const d = new Date(`${now}T00:00:00.000Z`);
  if (Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== now) {
    throw new BrasilInterfaceCryptoError(
      "invalid_argument",
      "icpCertificate.inspect",
      "now must be YYYY-MM-DD",
      "C-SIG-10",
      "now",
    );
  }
  return d;
}

function parseCert(certPem: string): X509Certificate {
  if (typeof certPem !== "string" || !certPem.includes("BEGIN CERTIFICATE")) {
    throw new BrasilInterfaceCryptoError(
      "invalid_input",
      "icpCertificate.inspect",
      "invalid PEM certificate",
      "icpCertificate.R1",
    );
  }
  try {
    return new X509Certificate(certPem);
  } catch {
    throw new BrasilInterfaceCryptoError(
      "invalid_input",
      "icpCertificate.inspect",
      "invalid PEM certificate",
      "icpCertificate.R1",
    );
  }
}

async function verifyChain(
  cert: X509Certificate,
  pkiCert: pkijs.Certificate,
  intermediatesPem: string[],
  rootsPem: string[] | undefined,
  checkDate: Date,
  purpose: CertificatePurpose,
): Promise<{ chainValid: boolean; failureReason: string | null }> {
  if (WEAK_SIG_OIDS.has(pkiCert.signatureAlgorithm.algorithmId)) {
    return { chainValid: false, failureReason: "weak_algorithm" };
  }
  if (!matchesPurpose(pkiCert, purpose)) {
    return { chainValid: false, failureReason: "wrong_purpose" };
  }
  if (checkDate < cert.validFromDate) {
    return { chainValid: false, failureReason: "not_yet_valid" };
  }
  if (checkDate > cert.validToDate) {
    return { chainValid: false, failureReason: "expired" };
  }

  try {
    const roots = (rootsPem && rootsPem.length > 0 ? rootsPem : DEFAULT_ROOTS_PEM).map((p) =>
      pkijs.Certificate.fromBER(toArrayBuffer(new X509Certificate(p).raw)),
    );
    const inters: pkijs.Certificate[] = [];
    for (const p of intermediatesPem) {
      try {
        inters.push(pkijs.Certificate.fromBER(toArrayBuffer(new X509Certificate(p).raw)));
      } catch {
        // Ignore unreadable extra intermediates
      }
    }
    const engine = new pkijs.CertificateChainValidationEngine({
      trustedCerts: roots,
      certs: [...inters, pkiCert],
      checkDate,
      findIssuer: limitedFindIssuer(),
    });
    const res = await engine.verify();
    if (!res.result) {
      const msg = (res.resultMessage ?? "").toLowerCase();
      if (msg.includes("expired") || msg.includes("validity"))
        return { chainValid: false, failureReason: "expired" };
      if (
        msg.includes("trust") ||
        msg.includes("root") ||
        msg.includes("issuer") ||
        msg.includes("chain") ||
        msg.includes("path") ||
        res.resultCode === 60
      ) {
        return { chainValid: false, failureReason: "unknown_root" };
      }
      return { chainValid: false, failureReason: "invalid_chain" };
    }
    const built = res.certificatePath ?? [];
    for (let i = 0; i < built.length; i++) {
      const c = built[i];
      const isRoot = i === built.length - 1;
      if (!isRoot && WEAK_SIG_OIDS.has(c.signatureAlgorithm.algorithmId)) {
        return { chainValid: false, failureReason: "weak_algorithm" };
      }
      const nodeCert = new X509Certificate(new Uint8Array(c.toSchema().toBER(false)));
      const modLen = nodeCert.publicKey.asymmetricKeyDetails?.modulusLength;
      if (
        nodeCert.publicKey.asymmetricKeyType === "rsa" &&
        typeof modLen === "number" &&
        modLen < 2048
      ) {
        return { chainValid: false, failureReason: "weak_algorithm" };
      }
    }
    return { chainValid: true, failureReason: null };
  } catch {
    return { chainValid: false, failureReason: "invalid_chain" };
  }
}

function matchesPurpose(pkiCert: pkijs.Certificate, purpose: CertificatePurpose): boolean {
  if (purpose === "any") return true;
  const purposes = extractPurposes(pkiCert);
  if (purpose === "signing") {
    return purposes.includes("digitalSignature") || purposes.includes("contentCommitment");
  }
  if (purpose === "clientAuth") {
    return purposes.includes("digitalSignature") && purposes.includes("clientAuth");
  }
  return false;
}

function extractPurposes(pkiCert: pkijs.Certificate): string[] {
  const out: string[] = [];
  const kuExt = pkiCert.extensions?.find((e) => e.extnID === OID_KU);
  if (kuExt?.parsedValue instanceof asn1js.BitString) {
    const byte0 = kuExt.parsedValue.valueBlock.valueHexView[0] ?? 0;
    if ((byte0 & 0x80) !== 0) out.push("digitalSignature");
    if ((byte0 & 0x40) !== 0) out.push("contentCommitment");
  }
  const ekuExt = pkiCert.extensions?.find((e) => e.extnID === OID_EKU);
  if (
    ekuExt?.parsedValue instanceof pkijs.ExtKeyUsage &&
    ekuExt.parsedValue.keyPurposes.includes(OID_CLIENT_AUTH)
  ) {
    out.push("clientAuth");
  }
  return out;
}

function extractIcpHolder(pkiCert: pkijs.Certificate): {
  kind: "eCPF" | "eCNPJ" | "other";
  cpf: string | null;
  cnpj: string | null;
} {
  let cpf: string | null = null;
  let cpfResp: string | null = null;
  let cnpj: string | null = null;
  const sanExt = pkiCert.extensions?.find((e) => e.extnID === OID_SAN);
  if (sanExt) {
    const parsed = asn1js.fromBER(sanExt.extnValue.valueBlock.valueHexView);
    if (parsed.offset !== -1 && parsed.result instanceof asn1js.Sequence) {
      for (const item of parsed.result.valueBlock.value) {
        if (
          item.idBlock.tagClass === 3 &&
          item.idBlock.tagNumber === 0 &&
          "value" in item.valueBlock
        ) {
          const vals = (item.valueBlock as { value: asn1js.AsnType[] }).value;
          if (vals.length >= 2 && vals[0] instanceof asn1js.ObjectIdentifier) {
            const oid = vals[0].valueBlock.toString();
            const raw = decodeAsn1String(vals[1]);
            if ((oid === OID_ICP_CPF || oid === OID_ICP_CPF_RESP) && raw.length >= 19) {
              const cand = raw.slice(8, 19);
              if (/^\d{11}$/.test(cand)) {
                if (oid === OID_ICP_CPF) cpf = cand;
                else cpfResp = cand;
              }
            } else if (oid === OID_ICP_CNPJ) {
              const up = raw.toUpperCase();
              if (/^[0-9A-Z]{12}\d{2}$/.test(up)) cnpj = up;
            }
          }
        }
      }
    }
  }
  cpf ??= cpfResp;
  if (cnpj !== null) return { kind: "eCNPJ", cpf, cnpj };
  if (cpf !== null) return { kind: "eCPF", cpf, cnpj: null };
  return { kind: "other", cpf: null, cnpj: null };
}

function decodeAsn1String(node: asn1js.AsnType): string {
  if (
    "value" in node.valueBlock &&
    Array.isArray((node.valueBlock as { value: asn1js.AsnType[] }).value)
  ) {
    const inner = (node.valueBlock as { value: asn1js.AsnType[] }).value[0];
    if (inner && "valueHexView" in inner.valueBlock) {
      return new TextDecoder()
        .decode((inner.valueBlock as { valueHexView: Uint8Array }).valueHexView)
        .trim();
    }
  }
  return "";
}
