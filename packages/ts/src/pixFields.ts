import * as cnpj from "./domains/cnpj.js";
import * as cpf from "./domains/cpf.js";
import { type BrasilInterfaceError, badArgument } from "./errors.js";
import { isAbsent, isRecord, rejectUndeclared } from "./options.js";

const MONEY = /^(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?$/u; // pixCharge.R5
const LONE_SURROGATE = /\p{Cs}/u; // UTF-8 cannot carry it, so it is not text (DEC-414)
const CONTROL = /\p{Cc}/u; // pixCharge.R2

/** Text as a JSON string. It has no control character, so only two characters need a backslash (pixCharge.R3). */
export function quote(text: string): string {
  return `"${text.replace(/["\\]/gu, "\\$&")}"`;
}

/** Hundredths with two places, in quotes. */
export function money(value: number): string {
  const digits = String(value).padStart(3, "0");
  return `"${digits.slice(0, -2)}.${digits.slice(-2)}"`;
}

/** Reads the text fields of a Pix API request in the order the caller asks, and throws at the first wrong one. */
export class FieldReader {
  /** The rule a control character breaks, when it is not the rule of the field. */
  protected readonly control: string | undefined;
  private readonly given: Readonly<Record<string, unknown>>;
  private readonly fn: string;
  private readonly shape: string;

  /** `shape` is the rule of a field that is missing or not text. */
  constructor(fn: string, shape: string, declared: readonly string[], fields: unknown) {
    this.fn = fn;
    this.shape = shape;
    if (!isRecord(fields)) {
      throw this.bad("fields", shape);
    }
    rejectUndeclared(fn, declared, fields);
    this.given = { ...fields };
  }

  bad(name: string, rule: string): BrasilInterfaceError {
    const [domain] = this.fn.split(".");
    return badArgument(this.fn, name, `${domain}.${rule}`, `bad ${name}`);
  }

  /** The text of a field, or undefined when it is absent. */
  optional(name: string): string | undefined {
    const value = this.given[name];
    if (isAbsent(value)) {
      return undefined;
    }
    if (typeof value !== "string") {
      throw this.bad(name, this.shape);
    }
    return value;
  }

  required(name: string): string {
    const text = this.optional(name);
    if (text === undefined) {
      throw this.bad(name, this.shape);
    }
    return text;
  }

  /** An amount above zero, in hundredths (pixCharge.R5). */
  positive(name: string, rule: string, text: string): number {
    const [, whole = "", places = ""] = MONEY.exec(text) ?? [];
    const value = Number(whole + places.padEnd(2, "0"));
    if (value === 0) {
      throw this.bad(name, rule);
    }
    return value;
  }

  /** A text of 1 to `max` characters, as a JSON string. */
  text(name: string, rule: string, max: number, text: string): string {
    if (LONE_SURROGATE.test(text)) {
      throw this.bad(name, this.shape);
    }
    const length = [...text].length;
    if (length < 1 || length > max) {
      throw this.bad(name, rule);
    }
    if (CONTROL.test(text)) {
      throw this.bad(name, this.control ?? rule);
    }
    return quote(text);
  }

  /** The member `"name":"text"` and a comma, or nothing when the field is absent. */
  member(json: string, name: string, rule: string, max: number): string {
    const text = this.optional(name);
    return text === undefined ? "" : `"${json}":${this.text(name, rule, max, text)},`;
  }

  /** The `cpf` or `cnpj` member of the payer. */
  document(id: string, rule: string): string {
    if (cpf.isValid(id)) {
      return `"cpf":"${cpf.parse(id)}"`;
    }
    if (cnpj.isValid(id)) {
      return `"cnpj":"${cnpj.parse(id)}"`;
    }
    throw this.bad("payerTaxId", rule);
  }

  /** Refuses a text that is not one of the codes. */
  choice(name: string, rule: string, codes: readonly string[], text: string): string {
    if (!codes.includes(text)) {
      throw this.bad(name, rule);
    }
    return text;
  }
}
