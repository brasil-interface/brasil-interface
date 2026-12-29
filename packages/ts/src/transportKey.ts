import { keyCheckDigit, mask } from "./digits.js";
import * as cnpj from "./domains/cnpj.js";
import * as cpf from "./domains/cpf.js";
import { badArgument, BrasilInterfaceError } from "./errors.js";
import { canonical, canonicalOrThrow, type Shape } from "./normalise.js";
import { isRecord } from "./options.js";

/** What differs between the CT-e key and the MDF-e key. Both number their rules the same way (R1 to R17). */
export interface KeyKind {
  /** `cteKey` or `mdfeKey`: the prefix of its functions and rules. */
  readonly domain: string;
  /** The emission types of each model (R5, R16). */
  readonly models: Readonly<Record<string, string>>;
  /** The first year of the document (R13). */
  readonly firstYear: number;
  /** Whether the series must fit the kind of issuer (mdfeKey.R18). */
  readonly seriesByIssuer: boolean;
  readonly shape: Shape;
}

/** The fields of a key, by position (R7). */
export interface KeyFields {
  uf: string;
  yearMonth: string;
  issuer: string;
  model: string;
  series: string;
  number: string;
  emissionType: string;
  numericCode: string;
  checkDigit: string;
}

const LAYOUT = /^[0-9]{6}[A-Z0-9]{12}[0-9]{26}$/u;
const SYMBOL = /[^0-9A-Za-z]/u;
const MASK = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd";
// The 27 IBGE codes of the UFs (R12).
const UF = /^(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])$/u;
const YEAR_MONTH = /^20[0-9]{2}-(?:0[1-9]|1[0-2])$/u;
const PADDED_CPF = /^000[0-9]{11}$/u;
const ZEROS = /^0+$/u;
const SERIES = /^[0-9]{1,3}$/u;
const PERSON_SERIES = /^9[2-6][0-9]$/u;
const NUMBER = /^(?!0+$)[0-9]{1,9}$/u;
const NUMERIC_CODE = /^[0-9]{8}$/u;

/** The kind of a key. Positions 7-18 may be upper-case letters (R4). The model is part of the shape (R5). */
export function keyKind(
  domain: string,
  models: Readonly<Record<string, string>>,
  firstYear: number,
  seriesByIssuer = false,
): KeyKind {
  const shape: Shape = {
    separators: " ",
    upper: true,
    pattern: new RegExp(
      `^[0-9]{6}[A-Z0-9]{12}[0-9]{2}(?:${Object.keys(models).join("|")})[0-9]{22}$`,
      "u",
    ),
    rule: `${domain}.R5`,
    broken: (s) => {
      if (s !== undefined && SYMBOL.test(s)) {
        return `${domain}.R2`;
      }
      if (s?.length !== 44) {
        return `${domain}.R1`;
      }
      return LAYOUT.test(s) ? `${domain}.R5` : `${domain}.R4`;
    },
  };
  return { domain, models, firstYear, seriesByIssuer, shape };
}

/** Whether position 44 is the check digit of the first 43 characters (R6). */
function checkOk(s: string): boolean {
  return s.charAt(43) === keyCheckDigit(s.slice(0, 43));
}

export function isValidKey(kind: KeyKind, value: string): boolean {
  const s = canonical(value, kind.shape);
  return s !== undefined && checkOk(s);
}

export function formatKey(kind: KeyKind, value: string): string {
  return mask(MASK, canonicalOrThrow(`${kind.domain}.format`, value, kind.shape));
}

export function parseKey(kind: KeyKind, value: string): string {
  return canonicalOrThrow(`${kind.domain}.parse`, value, kind.shape);
}

export function readKey(kind: KeyKind, value: string): KeyFields {
  const fn = `${kind.domain}.getInfo`;
  const s = canonicalOrThrow(fn, value, kind.shape);
  if (!checkOk(s)) {
    throw new BrasilInterfaceError("invalid_check_digit", fn, `${fn}: check digit does not match`, {
      rule: `${kind.domain}.R6`,
    });
  }
  return {
    uf: s.slice(0, 2),
    yearMonth: `20${s.slice(2, 4)}-${s.slice(4, 6)}`,
    issuer: s.slice(6, 20),
    model: s.slice(20, 22),
    series: s.slice(22, 25),
    number: s.slice(25, 34),
    emissionType: s.charAt(34),
    numericCode: s.slice(35, 43),
    checkDigit: s.charAt(43),
  };
}

/** The 14 characters of an issuer: a CNPJ, or a CPF after three zeros. Undefined when it is neither, or all zeros (R14). */
function issuerOf(value: string): string | undefined {
  if (cnpj.isValid(value)) {
    const company = cnpj.parse(value);
    return ZEROS.test(company) ? undefined : company;
  }
  const person = PADDED_CPF.test(value) ? value.slice(3) : value;
  return cpf.isValid(person) ? `000${cpf.parse(person)}` : undefined;
}

/** How `build` reads a field: its rule, and its characters in the key, or undefined when it breaks that rule. */
interface FieldReader {
  readonly name: string;
  readonly rule: string;
  readonly read: (s: string, kind: KeyKind, model: string) => string | undefined;
}

// In the order of the key, which is the order they are checked in (R11). `model` is the model already read.
const READERS: readonly FieldReader[] = [
  { name: "uf", rule: "R12", read: (s) => (UF.test(s) ? s : undefined) },
  {
    name: "yearMonth",
    rule: "R13",
    read: (s, kind) =>
      YEAR_MONTH.test(s) && Number(s.slice(0, 4)) >= kind.firstYear
        ? s.slice(2, 4) + s.slice(5)
        : undefined,
  },
  { name: "issuer", rule: "R14", read: issuerOf },
  {
    name: "model",
    rule: "R5",
    read: (s, kind) => (Object.hasOwn(kind.models, s) ? s : undefined),
  },
  { name: "series", rule: "R15", read: (s) => (SERIES.test(s) ? s.padStart(3, "0") : undefined) },
  { name: "number", rule: "R15", read: (s) => (NUMBER.test(s) ? s.padStart(9, "0") : undefined) },
  {
    name: "emissionType",
    rule: "R16",
    read: (s, kind, model) => (s.length === 1 && kind.models[model]?.includes(s) ? s : undefined),
  },
  {
    name: "numericCode",
    rule: "R17",
    read: (s) => (NUMERIC_CODE.test(s) ? s : undefined),
  },
];

/** Whether the series is of a company, or of a person: 920 to 969, or any in the emission type 3 (mdfeKey.R18). */
function seriesFits(isCompany: boolean, body: string): boolean {
  const reserved = PERSON_SERIES.test(body.slice(22, 25));
  return isCompany ? !reserved : reserved || body.charAt(34) === "3";
}

/**
 * Builds a key from its fields (R11). The first wrong one throws. `only` is the model of a kind that has just one,
 * which its record does not have.
 */
export function buildKey(kind: KeyKind, fields: unknown, only?: string): string {
  const fn = `${kind.domain}.build`;
  if (!isRecord(fields)) {
    throw badArgument(fn, "fields", `${kind.domain}.R11`, "fields must be an object");
  }
  const taken = READERS.filter(({ name }) => name !== "model" || only === undefined);
  const unknown = Object.keys(fields).find((key) => !taken.some(({ name }) => name === key));
  if (unknown !== undefined) {
    throw badArgument(fn, unknown, "C-OPT-1", `unknown field ${unknown}`);
  }
  const given: Record<string, unknown> = { ...fields, ...(only !== undefined && { model: only }) };
  let body = "";
  for (const { name, rule, read } of READERS) {
    const value = given[name];
    const text = typeof value === "string" ? read(value, kind, body.slice(20, 22)) : undefined;
    if (text === undefined) {
      const broken = typeof value === "string" ? rule : "R11";
      throw badArgument(fn, name, `${kind.domain}.${broken}`, `bad ${name}`);
    }
    body += text;
  }
  if (kind.seriesByIssuer && !seriesFits(cnpj.isValid(String(given["issuer"])), body)) {
    throw badArgument(fn, "series", `${kind.domain}.R18`, "the series does not fit the issuer");
  }
  return body + keyCheckDigit(body);
}
