import { nfeRejectionNfeRejection as rows } from "../generated/nfeRejectionNfeRejection.js";
import { canonical, type Shape } from "../normalise.js";

/** The record of an NF-e/NFC-e SEFAZ status or rejection code (`cStat`), as {@link get} returns it (R3). */
export interface NfeRejectionInfo {
  /** The 3- or 4-digit `cStat` code. */
  readonly code: string;
  /** The category: `processing`, `rejected`, or `denied`. */
  readonly category: string;
  /** The official message from MOC 7.0 Anexo I §4.4 or an in-force Nota Técnica. */
  readonly message: string;
  /** Actionable fix guidance derived from the official MOC 7.0 rule for common codes, or null. */
  readonly fix: string | null;
}

const SHAPE: Shape = {
  separators: " ",
  upper: false,
  pattern: /^[0-9]{3,4}$/u,
  rule: "nfeRejection.R1",
};

/**
 * Whether the value is a known 3- or 4-digit `cStat` code in the bundled table (MOC 7.0 Anexo I + in-force NTs through 2026-12-24).
 * A `false` result can also mean a newer SEFAZ code not yet in the bundled table.
 */
export function isValid(value: string): boolean {
  return get(value) !== null;
}

/**
 * The record of a 3- or 4-digit `cStat` code, or `null` when malformed or not in the bundled table (C-NULL-1).
 * A `null` result can also mean a newer SEFAZ code not yet in the bundled table. Never throws.
 */
export function get(value: string): NfeRejectionInfo | null {
  const s = canonical(value, SHAPE);
  if (s === undefined) {
    return null;
  }
  const row = rows.find(([code]) => code === s);
  return row === undefined
    ? null
    : { code: row[0], category: row[1], message: row[2], fix: row[3] };
}
