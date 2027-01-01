import { BrasilInterfaceError, badArgument } from "../errors.js";
import { trim } from "../normalise.js";
import { isRecord, rejectUndeclared } from "../options.js";
import * as cfop from "./cfop.js";
import * as cnpj from "./cnpj.js";
import * as cpf from "./cpf.js";
import * as csosn from "./csosn.js";
import * as cst from "./cst.js";
import * as ncm from "./ncm.js";
import * as nfeKey from "./nfeKey.js";

/** Input fields for {@link check} (`nfeCheck.R1`-`nfeCheck.R3`). */
export interface NfeCheckInput {
  readonly accessKey: string;
  readonly issuerCnpj: string;
  readonly recipientDocument: string;
  readonly productsTotalCents: number;
  readonly discountCents: number;
  readonly icmsDesonCents: number;
  readonly additionsCents: number;
  readonly invoiceTotalCents: number;
}

/** Input fields for {@link checkItem} (`nfeCheck.R4`). */
export interface NfeCheckItemInput {
  readonly ncmCode: string;
  readonly cfopCode: string;
  readonly taxSituation: string;
  readonly quantity: string;
  readonly unitPrice: string;
  readonly itemTotalCents: number;
}

const DEC_RE = /^([0-9]+)(?:\.([0-9]+))?$/u;

function isNonNegativeInt(value: number): boolean {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

/**
 * Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (`nfeCheck.R1`, `nfeCheck.R2`).
 * Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
 * NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
 */
export function expectedTotal(
  productsTotalCents: number,
  discountCents: number,
  icmsDesonCents: number,
  additionsCents: number,
): number {
  if (
    !(
      isNonNegativeInt(productsTotalCents) &&
      isNonNegativeInt(discountCents) &&
      isNonNegativeInt(icmsDesonCents) &&
      isNonNegativeInt(additionsCents)
    )
  ) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "nfeCheck.expectedTotal",
      "nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents",
      { rule: "nfeCheck.R1" },
    );
  }
  return productsTotalCents - discountCents - icmsDesonCents + additionsCents;
}

const CHECK_FIELDS = [
  "accessKey",
  "issuerCnpj",
  "recipientDocument",
  "productsTotalCents",
  "discountCents",
  "icmsDesonCents",
  "additionsCents",
  "invoiceTotalCents",
];

const ITEM_FIELDS = [
  "ncmCode",
  "cfopCode",
  "taxSituation",
  "quantity",
  "unitPrice",
  "itemTotalCents",
];

function checkRecord(fn: string, rule: string, fields: unknown, declared: readonly string[]): void {
  if (!isRecord(fields)) {
    throw badArgument(fn, "fields", rule, "fields must be an object");
  }
  rejectUndeclared(fn, declared, fields);
}

/**
 * Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (`nfeCheck.R3`).
 * Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
 * NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
 */
export function check(fields: NfeCheckInput): string[] {
  checkRecord("nfeCheck.check", "nfeCheck.R3", fields, CHECK_FIELDS);
  const {
    accessKey,
    issuerCnpj,
    recipientDocument,
    productsTotalCents,
    discountCents,
    icmsDesonCents,
    additionsCents,
    invoiceTotalCents,
  } = fields;
  const issues: string[] = [];
  const keyValid = nfeKey.isValid(accessKey);
  if (!keyValid) {
    issues.push("invalid_access_key");
  }
  const issuerValid = cnpj.isValid(issuerCnpj);
  if (!issuerValid) {
    issues.push("invalid_issuer_cnpj");
  }
  if (keyValid && issuerValid) {
    const keyIssuer = nfeKey.getInfo(accessKey).issuer;
    const canonicalIssuer = cnpj.parse(issuerCnpj);
    if (keyIssuer !== canonicalIssuer) {
      issues.push("issuer_key_mismatch");
    }
  }
  if (
    typeof recipientDocument === "string" &&
    trim(recipientDocument) !== "" &&
    !(cpf.isValid(recipientDocument) || cnpj.isValid(recipientDocument))
  ) {
    issues.push("invalid_recipient_document");
  }
  const amountsOk =
    isNonNegativeInt(productsTotalCents) &&
    isNonNegativeInt(discountCents) &&
    isNonNegativeInt(icmsDesonCents) &&
    isNonNegativeInt(additionsCents) &&
    isNonNegativeInt(invoiceTotalCents);
  if (amountsOk) {
    const expected = productsTotalCents - discountCents - icmsDesonCents + additionsCents;
    if (invoiceTotalCents !== expected) {
      issues.push("total_mismatch");
    }
  } else {
    issues.push("negative_amount");
  }
  return issues;
}

const ITEM_SCALE = 1_000_000_000_000n; // 10^12 (10^4 * 10^10 / 10^2)

function parseDecimalScaled(value: string, maxInt: number, maxFrac: number): bigint | null {
  if (typeof value !== "string") {
    return null;
  }
  const s = trim(value);
  const match = DEC_RE.exec(s);
  if (match === null || match[1] === undefined) {
    return null;
  }
  const intPart = match[1];
  const fracPart = match[2] ?? "";
  if (intPart.length > maxInt || fracPart.length > maxFrac) {
    return null;
  }
  return BigInt(intPart + fracPart.padEnd(maxFrac, "0"));
}

function roundHalfEvenDiv(numerator: bigint, denom: bigint): bigint {
  let q = numerator / denom;
  const r = numerator % denom;
  const twice = r * 2n;
  if (twice > denom || (twice === denom && q % 2n !== 0n)) {
    q += 1n;
  }
  return q;
}

/**
 * Checks NCM, CFOP, CST/CSOSN, and item total (`qCom * vUnCom` vs `vProd` with R$ 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item (`nfeCheck.R4`).
 */
export function checkItem(fields: NfeCheckItemInput): string[] {
  checkRecord("nfeCheck.checkItem", "nfeCheck.R4", fields, ITEM_FIELDS);
  const { ncmCode, cfopCode, taxSituation, quantity, unitPrice, itemTotalCents } = fields;
  const issues: string[] = [];
  if (!ncm.isValid(ncmCode)) {
    issues.push("invalid_ncm");
  }
  if (!cfop.isValid(cfopCode)) {
    issues.push("invalid_cfop");
  }
  if (!(cst.isValid(taxSituation) || csosn.isValid(taxSituation))) {
    issues.push("invalid_tax_situation");
  }
  const qScaled = parseDecimalScaled(quantity, 11, 4);
  const uScaled = parseDecimalScaled(unitPrice, 11, 10);
  if (qScaled === null || uScaled === null || !isNonNegativeInt(itemTotalCents)) {
    issues.push("invalid_amount");
  } else {
    const expectedCents = roundHalfEvenDiv(qScaled * uScaled, ITEM_SCALE);
    const diff = expectedCents - BigInt(itemTotalCents);
    if (diff > 1n || diff < -1n) {
      issues.push("item_total_mismatch");
    }
  }
  return issues;
}
