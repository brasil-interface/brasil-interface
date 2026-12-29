import { BrasilInterfaceError } from "../errors.js";
import { trim } from "../normalise.js";
import * as cnpj from "./cnpj.js";
import * as cpf from "./cpf.js";
import * as nfeKey from "./nfeKey.js";

function isNonNegativeInt(value: number): boolean {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

/**
 * Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (`nfeCheck.R1`, `nfeCheck.R2`).
 */
export function expectedTotal(
  productsTotalCents: number,
  discountCents: number,
  icmsDesonCents: number,
  additionsCents: number,
): number {
  if (
    !isNonNegativeInt(productsTotalCents) ||
    !isNonNegativeInt(discountCents) ||
    !isNonNegativeInt(icmsDesonCents) ||
    !isNonNegativeInt(additionsCents)
  ) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "nfeCheck.expectedTotal",
      "all monetary amounts must be non-negative integers in cents",
      { rule: "nfeCheck.R1" },
    );
  }
  return productsTotalCents - discountCents - icmsDesonCents + additionsCents;
}

/**
 * Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (`nfeCheck.R3`).
 */
export function check(
  accessKey: string,
  issuerCnpj: string,
  recipientDocument: string,
  productsTotalCents: number,
  discountCents: number,
  icmsDesonCents: number,
  additionsCents: number,
  invoiceTotalCents: number,
): string[] {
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
  if (typeof recipientDocument === "string" && trim(recipientDocument) !== "") {
    if (!cpf.isValid(recipientDocument) && !cnpj.isValid(recipientDocument)) {
      issues.push("invalid_recipient_document");
    }
  }
  const amountsOk =
    isNonNegativeInt(productsTotalCents) &&
    isNonNegativeInt(discountCents) &&
    isNonNegativeInt(icmsDesonCents) &&
    isNonNegativeInt(additionsCents) &&
    isNonNegativeInt(invoiceTotalCents);
  if (!amountsOk) {
    issues.push("negative_amount");
  } else {
    const expected = productsTotalCents - discountCents - icmsDesonCents + additionsCents;
    if (invoiceTotalCents !== expected) {
      issues.push("total_mismatch");
    }
  }
  return issues;
}
