import { buildKey, formatKey, isValidKey, keyKind, parseKey, readKey } from "../transportKey.js";

/** What {@link getInfo} returns for a valid CT-e access key (R7, R8). */
export interface CteKeyInfo {
  /** Positions 1-2: the IBGE code of the UF of the issuer (cUF). */
  uf: string;
  /** Positions 3-6 (AAMM) as `YYYY-MM`, with the year read as `20AA`. */
  yearMonth: string;
  /** Positions 7-20: the issuer CNPJ, which may have letters, or a CPF after three zeros. */
  issuer: string;
  /** Positions 21-22: 57 (CT-e), 64 (GTV-e) or 67 (CT-e OS). */
  model: string;
  /** Positions 23-25. */
  series: string;
  /** Positions 26-34. */
  number: string;
  /** Position 35: the type of emission. */
  emissionType: string;
  /** Positions 36-43: the numeric code. */
  numericCode: string;
  /** Position 44: the check digit (R6). */
  checkDigit: string;
}

/** The fields {@link build} takes, all text (R11). */
export interface CteKeyInput {
  /** The IBGE code of the UF of the issuer, such as `35` (R12). */
  uf: string;
  /** The month of issue, `YYYY-MM`, from 2009 (R13). */
  yearMonth: string;
  /** A valid CNPJ or CPF, masked or not (R14). */
  issuer: string;
  /** `57` (CT-e), `64` (GTV-e) or `67` (CT-e OS) (R5). */
  model: string;
  /** 1 to 3 digits (R15). */
  series: string;
  /** 1 to 9 digits, not zero (R15). */
  number: string;
  /** The type of emission, one the model has (R16). */
  emissionType: string;
  /** The 8 digits the issuer drew (R17). */
  numericCode: string;
}

const KIND = keyKind("cteKey", { "57": "134578", "64": "1278", "67": "1578" }, 2009);

/**
 * Tells whether the value is a CT-e access key: 44 characters after normalisation, the layout of R4, a model of R5
 * and the check digit of R6 right. Never throws because of the value; a non-string value gives `false`.
 */
export function isValid(value: string): boolean {
  return isValidKey(KIND, value);
}

/**
 * Formats the 44 characters in groups of four, separated by spaces (R9). Throws `BrasilInterfaceError`
 * (`invalid_input`) for a value of the wrong shape or model. Does not check the check digit.
 */
export function format(value: string): string {
  return formatKey(KIND, value);
}

/**
 * Returns the 44-character canonical form (R10). Throws `BrasilInterfaceError` (`invalid_input`) for a value of the
 * wrong shape or model. Does not check the check digit.
 */
export function parse(value: string): string {
  return parseKey(KIND, value);
}

/**
 * The fields of a valid CT-e access key. Throws for an invalid value (`invalid_input` for the shape or the model,
 * `invalid_check_digit` for the check digit); never returns partial info.
 */
export function getInfo(value: string): CteKeyInfo {
  return readKey(KIND, value);
}

/**
 * Builds a CT-e access key from its fields and computes the check digit (R11). Throws `BrasilInterfaceError`
 * (`invalid_argument`) for the first field that is wrong, or for one the record does not have.
 */
export function build(fields: CteKeyInput): string {
  return buildKey(KIND, fields);
}
