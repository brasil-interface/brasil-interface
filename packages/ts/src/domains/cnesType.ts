import { cnesTypeCnesType as rows } from "../generated/cnesTypeCnesType.js";
import { canonical, type Shape } from "../normalise.js";

/** A CNES health facility type record, as {@link get} and {@link list} return it (cnesType.R3). */
export interface CnesTypeInfo {
  /** The canonical 2-digit ASCII code (`"01"` to `"85"`). */
  readonly code: string;
  /** The verbatim `descricao_tipo_unidade` from the Ministério da Saúde Open Data API. */
  readonly description: string;
}

type Row = (typeof rows)[number];

const SHAPE: Shape = {
  separators: "",
  upper: false,
  pattern: /^[0-9]{1,2}$/u,
  rule: "cnesType.R1",
};

function toInfo([code, description]: Row): CnesTypeInfo {
  return { code, description };
}

/** Whether the value is one of the 39 CNES facility type codes, after R1 (cnesType.R2). */
export function isValid(value: string): boolean {
  return get(value) !== null;
}

/**
 * The CNES facility type record for a 1- or 2-digit code (left-zero-padded to 2 digits),
 * or `null` when malformed or not in the table (C-NULL-1). Never throws.
 */
export function get(value: string): CnesTypeInfo | null {
  const s = canonical(value, SHAPE);
  if (s === undefined) {
    return null;
  }
  const code = s.padStart(2, "0");
  const row = rows.find(([c]) => c === code);
  return row === undefined ? null : toInfo(row);
}

/** All 39 CNES facility types, in ascending code order (cnesType.R4, C-NULL-2). */
export function list(): readonly CnesTypeInfo[] {
  return rows.map(toInfo);
}
