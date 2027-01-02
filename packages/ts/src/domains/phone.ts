import { DIGITS, randomChars, randomIndex } from "../digits.js";
import { BrasilInterfaceError, badArgument } from "../errors.js";
import { phoneAreaCodes, phoneSubscribers } from "../generated/data.js";
import { parseDay } from "../isoDate.js";
import { bounded, canonical, canonicalOrThrow, type Shape, trim } from "../normalise.js";
import { flagOf, isAbsent, rejectUndeclared } from "../options.js";

/** Options for {@link isValid}. */
export interface IsValidOptions {
  /** ISO date, `YYYY-MM-DD`: only the prefixes that hold on that day count. Default: either period (phone.R19). */
  asOf?: string;
}

/** Options for {@link isValidLandline}. */
export interface IsValidLandlineOptions {
  /** ISO date, `YYYY-MM-DD`: only the prefixes that hold on that day count. Default: either period (phone.R19). */
  asOf?: string;
}

/** Options for {@link isValidMobile}. */
export interface IsValidMobileOptions {
  /** ISO date, `YYYY-MM-DD`: only the prefixes that hold on that day count. Default: either period (phone.R19). */
  asOf?: string;
}

/** Options for {@link generate}. */
export interface GenerateOptions {
  /** Return `DD 9NNNN-NNNN` instead of 11 digits. Default `false`. */
  formatted?: boolean;
}

// Separators (C-NORM-3): parentheses, hyphen and space. `+` is never a separator (phone.R2).
const SHAPE: Shape = {
  separators: "()- ",
  upper: false,
  pattern: /^[0-9]{10,11}$/u,
  rule: "phone.R1",
  steps: { symbol: "phone.R2", alphabet: "phone.R1", length: "phone.R1", chars: /[0-9]/u },
};
/*
 * isValid, isValidLandline and isValidMobile have a one-argument overload for `filter` and `map`, which pass the index.
 * One signature with an optional parameter would not compile there (DEC-802).
 */

const DDDS: readonly string[] = Object.keys(phoneAreaCodes);

/** CNG service numbers (R15): 10 digits, series 300, 303, 500, 800 or 900. */
const SERVICE = /^(?:300|303|500|800|900)[0-9]{7}$/u;

/**
 * The kind of subscriber of a canonical number, undefined when no prefix fits (R4, R5, R18). Only the prefixes
 * that hold on `date` count, or every prefix without one (R17).
 */
function kindOf(s: string, date?: string): string | undefined {
  return phoneSubscribers.find(
    (row) =>
      (row.kind === "landline") === (s.length === 10) &&
      s.startsWith(row.prefix, 2) &&
      (date === undefined || ((row.validFrom ?? date) <= date && date <= (row.validUntil ?? date))),
  )?.kind;
}

/** The canonical form of a value that passes R1, R2 and the subscriber rule. Throws `invalid_input` otherwise. */
function shapeOrThrow(fn: string, value: unknown): string {
  const s = canonicalOrThrow(fn, value, SHAPE);
  if (kindOf(s) === undefined) {
    const rule = s.length === 11 ? "phone.R4" : "phone.R5";
    throw new BrasilInterfaceError("invalid_input", fn, `${fn}: subscriber shape is wrong`, {
      rule,
    });
  }
  return s;
}

/**
 * The kind of subscriber of a valid number (R1, R2, R3 and a prefix that holds); undefined otherwise. Reads `asOf`
 * first (R19). A number in place of the options is the index `filter` and `map` pass, and is ignored (DEC-100).
 */
function validKind(
  fn: string,
  value: unknown,
  given: { asOf?: string } | undefined,
): string | undefined {
  const options = typeof given === "number" ? undefined : given;
  rejectUndeclared(fn, ["asOf"], options);
  const asOf = options?.asOf;
  if (!isAbsent(asOf) && parseDay(asOf) === undefined) {
    throw badArgument(fn, "asOf", "C-OPT-2", "asOf is not an ISO date");
  }
  const s = canonical(value, SHAPE);
  return s !== undefined && DDDS.includes(s.slice(0, 2)) ? kindOf(s, asOf ?? undefined) : undefined;
}

/** The display mask: `DD NNNN-NNNN` for a fixed number, `DD NNNNN-NNNN` for a 9-digit subscriber (R10). */
function mask(s: string): string {
  const split = s.length === 10 ? 6 : 7;
  return `${s.slice(0, 2)} ${s.slice(2, split)}-${s.slice(split)}`;
}

/**
 * Tells whether the value is a valid phone number: a DDD from the table and a subscriber number with a prefix
 * that holds on `asOf`, or before or after 1 March 2027 without it (R1-R6, R8, R17). Never throws because of the
 * value; a non-string value gives `false`.
 */
export function isValid(value: string, options: IsValidOptions | undefined): boolean;
export function isValid(value: string): boolean;
export function isValid(value: string, options?: IsValidOptions): boolean {
  return validKind("phone.isValid", value, options) !== undefined;
}

/** Tells whether the value is a valid fixed (landline) number (R13), on `asOf` when given. */
export function isValidLandline(
  value: string,
  options: IsValidLandlineOptions | undefined,
): boolean;
export function isValidLandline(value: string): boolean;
export function isValidLandline(value: string, options?: IsValidLandlineOptions): boolean {
  return validKind("phone.isValidLandline", value, options) === "landline";
}

/** Tells whether the value is a valid mobile number (R14), on `asOf` when given. */
export function isValidMobile(value: string, options: IsValidMobileOptions | undefined): boolean;
export function isValidMobile(value: string): boolean;
export function isValidMobile(value: string, options?: IsValidMobileOptions): boolean {
  return validKind("phone.isValidMobile", value, options) === "mobile";
}

/**
 * Tells whether the value is a CNG service number: 10 digits after trim and separators, in series
 * 300, 303, 500, 800 or 900 (R15). No DDD check; 3-digit utility codes are not accepted (R16).
 */
export function isValidService(value: string): boolean {
  const s = canonical(value, SHAPE);
  return s !== undefined && SERVICE.test(s);
}

/**
 * Formats as `DD NNNN-NNNN` (fixed) or `DD NNNNN-NNNN` (9 digits). Checks the shape and the subscriber
 * rule only, not the DDD (R10). Throws {@link BrasilInterfaceError} (`invalid_input`) otherwise.
 */
export function format(value: string): string {
  return mask(shapeOrThrow("phone.format", value));
}

/**
 * Returns the canonical form (digits only, DDD and subscriber) of a value that passes the shape and
 * subscriber checks of `format`, without the DDD check (R11). Throws {@link BrasilInterfaceError}
 * (`invalid_input`) otherwise.
 */
export function parse(value: string): string {
  return shapeOrThrow("phone.parse", value);
}

/**
 * Removes a leading `+55` and the blanks after it (R9). Any other value comes back trimmed and unchanged.
 * Throws {@link BrasilInterfaceError} (`invalid_input`) for an empty value, or one with nothing after `+55`.
 */
export function removeInternationalDialingCode(value: string): string {
  const t = bounded(value);
  if (t === undefined || t === "") {
    throw new BrasilInterfaceError(
      "invalid_input",
      "phone.removeInternationalDialingCode",
      "phone.removeInternationalDialingCode: value is empty",
      {
        rule: "phone.R9",
      },
    );
  }
  if (!t.startsWith("+55")) {
    return t;
  }
  const rest = trim(t.slice(3));
  if (rest === "") {
    throw new BrasilInterfaceError(
      "invalid_input",
      "phone.removeInternationalDialingCode",
      "phone.removeInternationalDialingCode: nothing after +55",
      {
        rule: "phone.R9",
      },
    );
  }
  return rest;
}

/**
 * Generates a valid mobile phone number: a random DDD from the table and a subscriber starting with 9.
 * **Test data only**: a generated number can belong to a real person.
 */
export function generate(options?: GenerateOptions): string {
  rejectUndeclared("phone.generate", ["formatted"], options);
  const formatted = flagOf("phone.generate", "formatted", options?.formatted);
  const [ddd = ""] = DDDS.slice(randomIndex(DDDS.length), DDDS.length);
  const s = `${ddd}9${randomChars(8, DIGITS)}`;
  return formatted ? mask(s) : s;
}
