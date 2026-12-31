import { X509Certificate, webcrypto } from "node:crypto";
import * as asn1js from "asn1js";
import * as pkijs from "pkijs";
import { DEFAULT_ROOTS_PEM } from "./roots.js";

const ENGINE = {
  name: "node",
  crypto: webcrypto as unknown as Crypto,
  subtle: webcrypto.subtle as unknown as SubtleCrypto,
};
pkijs.setEngine("node", new pkijs.CryptoEngine(ENGINE));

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
const OID_NAME_CONSTRAINTS = "2.5.29.30";
/** The critical extensions that pkijs or this file handles (icpCertificate.R3). */
const HANDLED_CRITICAL = new Set([
  OID_SAN,
  OID_KU,
  OID_EKU,
  "2.5.29.19", // basicConstraints
  "2.5.29.32", // certificatePolicies
  "2.5.29.33", // policyMappings
  "2.5.29.36", // policyConstraints
  "2.5.29.54", // inhibitAnyPolicy
]);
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
 * icpCertificate.R3: pkijs follows every route and checks the signature against every candidate, so
 * its search stops after this many issuer lookups or signature checks.
 */
const MAX_ISSUER_LOOKUPS = 100;
const MAX_SIGNATURE_CHECKS = 500;
/** icpCertificate.R1: the longest PEM text that is read. */
const MAX_PEM_CHARS = 65_536;
/** icpCertificate.R1: the most characters all intermediates can have together. */
const MAX_INTERMEDIATES_CHARS = 524_288;

/** ChainValidationCode of pkijs, and the codes of its basicCheck, that have a reason of their own. */
const PKIJS_REASONS = new Map([
  [8, "expired"],
  [9, "unknown_root"], // the path has one certificate
  [10, "unknown_root"], // the names do not chain
  [60, "unknown_root"], // noPath
  [97, "unknown_root"], // noValidPath
]);

/**
 * icpCertificate.R2: only spaces are dropped around a value, and the eight characters before the
 * CPF are printable ASCII, so another character in front never shifts the digits.
 */
const CPF_VALUE = /^ *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})/;
const CNPJ_VALUE = /^ *([0-9A-Za-z]{12}[0-9]{2}) *$/;

function tbsKey(certificate: pkijs.Certificate): string {
  return Buffer.from(certificate.tbsView).toString("base64");
}

class SearchLimitError extends Error {}

/** Crypto engine of one pkijs validation: past the limit every signature check fails at once. */
class LimitedCryptoEngine extends pkijs.CryptoEngine {
  signatureChecks = 0;

  override verifyWithPublicKey(
    ...args: Parameters<pkijs.CryptoEngine["verifyWithPublicKey"]>
  ): Promise<boolean> {
    this.signatureChecks += 1;
    if (this.signatureChecks > MAX_SIGNATURE_CHECKS) throw new SearchLimitError();
    return super.verifyWithPublicKey(...args);
  }
}

/**
 * Issuer lookup for one pkijs validation. pkijs has no limit on the length of a path or on its
 * search and no guard against loops, so this hook counts the CAs and the lookups. A certificate
 * given back as its own issuer ends that path; pkijs then drops it, because it has no trusted root.
 * pkijs checks the dates only on the path it picked, so CAs valid at checkDate hide the others.
 */
function limitedFindIssuer(
  checkDate: Date,
  limited: LimitedCryptoEngine,
): pkijs.FindIssuerCallback {
  const depths = new WeakMap<pkijs.Certificate, number>();
  const known = new Map<string, Promise<pkijs.Certificate[]>>();
  let lookups = 0;
  return async (certificate, engine, crypto) => {
    lookups += 1;
    const key = tbsKey(certificate);
    const issuers = known.get(key) ?? engine.defaultFindIssuer(certificate, engine, crypto);
    known.set(key, issuers);
    const depth = depths.get(certificate) ?? 0;
    const found = await issuers;
    if (lookups > MAX_ISSUER_LOOKUPS || limited.signatureChecks > MAX_SIGNATURE_CHECKS) {
      throw new SearchLimitError();
    }
    const allowed = found.filter((c) => depth < MAX_CHAIN_CAS || engine.trustedCerts.includes(c));
    const current = allowed.filter(
      (c) => c.notBefore.value <= checkDate && c.notAfter.value >= checkDate,
    );
    const next = (current.length > 0 ? current : allowed).map((c) => {
      if (engine.trustedCerts.includes(c)) return c;
      // A copy, because the same CA can be at another depth of another path.
      const copy = new pkijs.Certificate({ schema: c.toSchema() });
      depths.set(copy, depth + 1);
      return copy;
    });
    return next.length > 0 ? next : [certificate];
  };
}

/** RFC 5280, 4.2.1.9, which pkijs does not check. The path goes from the certificate to the root. */
function breaksPathLen(path: pkijs.Certificate[]): boolean {
  let casBelow = 0;
  for (const ca of path.slice(1)) {
    for (const ext of ca.extensions ?? []) {
      const limit =
        ext.parsedValue instanceof pkijs.BasicConstraints
          ? ext.parsedValue.pathLenConstraint
          : undefined;
      if (limit === undefined) continue;
      const most = typeof limit === "number" ? BigInt(limit) : limit.toBigInt();
      if (BigInt(casBelow) > most) return true;
    }
    if (!ca.subject.isEqual(ca.issuer)) casBelow += 1;
  }
  return false;
}

/**
 * An extension that pkijs does not hold the path to: a critical one it does not know, which it lets
 * pass, or nameConstraints, which it does not compare with the directoryName and otherName of a SAN.
 */
function hasUnhandledExtension(path: pkijs.Certificate[]): boolean {
  return path
    .slice(0, -1) // the root is trusted as it is
    .flatMap((certificate) => certificate.extensions ?? [])
    .some(
      ({ extnID, critical }) =>
        extnID === OID_NAME_CONSTRAINTS || (critical && !HANDLED_CRITICAL.has(extnID)),
    );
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
  const intermediatesPem = options.intermediatesPem ?? [];
  if (intermediatesPem.reduce((sum, pem) => sum + pem.length, 0) > MAX_INTERMEDIATES_CHARS) {
    throw new BrasilInterfaceCryptoError(
      "invalid_argument",
      "icpCertificate.inspect",
      "intermediatesPem too long",
      "icpCertificate.R1",
      "intermediatesPem",
    );
  }
  const [cert, pkiCert] = parseCert(certPem);
  const { kind, cpf, cnpj } = extractIcpHolder(pkiCert);
  const purposes = extractPurposes(pkiCert);
  const { chainValid, failureReason } = await verifyChain(
    cert,
    pkiCert,
    intermediatesPem,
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

function readPem(pem: string): X509Certificate {
  if (pem.length > MAX_PEM_CHARS) throw new RangeError("PEM text too long");
  return new X509Certificate(pem);
}

function parseCert(certPem: string): [X509Certificate, pkijs.Certificate] {
  if (typeof certPem !== "string" || !certPem.includes("BEGIN CERTIFICATE")) {
    throw new BrasilInterfaceCryptoError(
      "invalid_input",
      "icpCertificate.inspect",
      "invalid PEM certificate",
      "icpCertificate.R1",
    );
  }
  try {
    const cert = readPem(certPem);
    return [cert, pkijs.Certificate.fromBER(toArrayBuffer(cert.raw))];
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
    const raws = new Map([[pkiCert, cert.raw]]);
    const roots = (rootsPem && rootsPem.length > 0 ? rootsPem : DEFAULT_ROOTS_PEM).map((p) => {
      const { raw } = readPem(p);
      const root = pkijs.Certificate.fromBER(toArrayBuffer(raw));
      raws.set(root, raw);
      return root;
    });
    // pkijs drops doubles by tbsView and then checks the last certificate that is left, so nothing
    // in the list may be a double of the given one. A root that is given needs no other certificate.
    const own = roots.filter((root) => raws.get(root)?.equals(cert.raw));
    const seen = new Set([...roots, pkiCert].map(tbsKey));
    const inters: pkijs.Certificate[] = [];
    for (const p of own.length > 0 ? [] : intermediatesPem) {
      try {
        const inter = pkijs.Certificate.fromBER(toArrayBuffer(readPem(p).raw));
        if (!seen.has(tbsKey(inter))) inters.push(inter);
        seen.add(tbsKey(inter));
      } catch {
        // Ignore unreadable extra intermediates
      }
    }
    const limited = new LimitedCryptoEngine(ENGINE);
    const engine = new pkijs.CertificateChainValidationEngine({
      trustedCerts: own.length > 0 ? own : roots,
      certs: [...inters, pkiCert],
      checkDate,
      findIssuer: limitedFindIssuer(checkDate, limited),
    });
    const res = await engine.verify({}, limited);
    if (!res.result) {
      if (res.error instanceof SearchLimitError) {
        return { chainValid: false, failureReason: "unknown_root" };
      }
      const failureReason = PKIJS_REASONS.get(res.resultCode) ?? "invalid_chain";
      return { chainValid: false, failureReason };
    }
    const built = res.certificatePath ?? [];
    const first = raws.get(built[0]);
    const last = raws.get(built[built.length - 1]);
    if (!first?.equals(cert.raw) || !roots.some((root) => last && raws.get(root)?.equals(last))) {
      return { chainValid: false, failureReason: "unknown_root" };
    }
    if (breaksPathLen(built) || hasUnhandledExtension(built)) {
      return { chainValid: false, failureReason: "invalid_chain" };
    }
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
            const raw = stringValue(vals[1]);
            if (oid === OID_ICP_CPF) cpf = CPF_VALUE.exec(raw)?.[1] ?? cpf;
            else if (oid === OID_ICP_CPF_RESP) cpfResp = CPF_VALUE.exec(raw)?.[1] ?? cpfResp;
            else if (oid === OID_ICP_CNPJ) {
              cnpj = CNPJ_VALUE.exec(raw)?.[1].toUpperCase() ?? cnpj;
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

/** The bytes in an otherName's [0] as Latin-1 text; "" for a type R2 does not allow. */
function stringValue(node: asn1js.AsnType): string {
  const inner = node instanceof asn1js.Constructed ? node.valueBlock.value[0] : undefined;
  if (
    (inner instanceof asn1js.OctetString ||
      inner instanceof asn1js.PrintableString ||
      inner instanceof asn1js.Utf8String ||
      inner instanceof asn1js.IA5String) &&
    !inner.idBlock.isConstructed
  ) {
    return Buffer.from(inner.valueBlock.valueHexView).toString("latin1");
  }
  return "";
}
