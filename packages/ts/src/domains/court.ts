import { courtCourt as rows } from "../generated/courtCourt.js";
import { canonical, type Shape } from "../normalise.js";

/** A court or body, as {@link get} and {@link list} return it (court.R6). */
export interface CourtInfo {
  /** The three digits of `J.TR`, with no separator, e.g. `826`. */
  readonly code: string;
  /** The branch of the judiciary, `J`: one digit. */
  readonly branch: string;
  /** The court inside the branch, `TR`: two digits. */
  readonly court: string;
  /** The acronym, e.g. `TJSP`. `TRE-SP` and `1ª CJM` are labels of this library (R3). */
  readonly acronym: string;
  /** The name in the CNJ directory of courts, or in Annex V for a military circuit (R2). */
  readonly name: string;
}

const SHAPE: Shape = {
  separators: ".- ",
  upper: false,
  pattern: /^[0-9]{3}$/u,
  rule: "court.R4",
};

function toInfo([code, branch, court, acronym, name]: (typeof rows)[number]): CourtInfo {
  return { code, branch, court, acronym, name };
}

/** Whether the value is one of the 107 court codes of the CNJ, after R4 (R5). Never throws. */
export function isValid(value: string): boolean {
  return get(value) !== null;
}

/** The court of a `J.TR` code, or `null` when it is not one of the 107 codes (R6, C-NULL-1). Never throws. */
export function get(value: string): CourtInfo | null {
  const code = canonical(value, SHAPE);
  const row = code === undefined ? undefined : rows.find((r) => r[0] === code);
  return row === undefined ? null : toInfo(row);
}

/** The 107 courts and bodies, in ascending code order (R7). */
export function list(): readonly CourtInfo[] {
  return rows.map(toInfo);
}
