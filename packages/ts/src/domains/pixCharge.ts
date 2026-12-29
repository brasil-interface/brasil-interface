import { BrasilInterfaceError, badArgument } from "../errors.js";
import { Calendar, rowsFor } from "../holidays.js";
import { inRange, isoDate, parseDay } from "../isoDate.js";
import { bounded, trimmed } from "../normalise.js";
import { isAbsent, isRecord, rejectUndeclared } from "../options.js";
import * as cnpj from "./cnpj.js";
import * as cpf from "./cpf.js";
import * as pixKey from "./pixKey.js";

/** The fields {@link buildImmediate} takes, all text. */
export interface ImmediateChargeInput {
  /** The Pix key that receives (R4). */
  receiver: string;
  /** The amount in reais, such as `37.00` (R5). */
  amount: string;
  /** The CPF or CNPJ of the payer, masked or not (R6). Comes with `payerName`. */
  payerTaxId?: string | null;
  /** The name of the payer, up to 200 characters (R7). */
  payerName?: string | null;
  /** The time to live in seconds (R8). Without it, one day. */
  expiration?: string | null;
  /** The text shown to the payer, up to 140 characters (R9). */
  message?: string | null;
}

/** The fields {@link buildDue} takes, all text. */
export interface DueChargeInput {
  /** The Pix key that receives (R4). */
  receiver: string;
  /** The amount in reais, such as `123.45` (R5). */
  amount: string;
  /** The due date, `YYYY-MM-DD` (R10). */
  dueDate: string;
  /** The CPF or CNPJ of the payer, masked or not (R6). */
  payerTaxId: string;
  /** The name of the payer, up to 200 characters (R7). */
  payerName: string;
  /** For how many days after the due date it can be paid (R11). Without it, 30. */
  validityDays?: string | null;
  /** `1` fixed amount, `2` percent (R12). */
  fineType?: string | null;
  fineValue?: string | null;
  /** `1` to `8`: amount or percent, per day, month or year, in calendar or business days (R13). */
  interestType?: string | null;
  interestValue?: string | null;
  /** `1` fixed amount, `2` percent (R14). */
  rebateType?: string | null;
  rebateValue?: string | null;
  /** `1` and `2` until `discountDate`; `3` to `6` for each day of early payment (R15). */
  discountType?: string | null;
  discountValue?: string | null;
  /** The last day of a discount of type `1` or `2`. */
  discountDate?: string | null;
  /** The text shown to the payer, up to 140 characters (R9). */
  message?: string | null;
}

/** Options for {@link getLastPaymentDate}. */
export interface GetLastPaymentDateOptions {
  /** The UF of the payer, e.g. `"SP"`. Adds that UF's holidays to the national ones. */
  uf?: string;
}

const TXID = /^[0-9A-Za-z]{26,35}$/u;
const MONEY = /^(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?$/u;
const SECONDS = /^[0-9]{1,10}$/u;
const MAX_SECONDS = 2_147_483_647;
const DAYS = /^[0-9]{1,4}$/u;
const CONTROL = /\p{Cc}/u;
const HUNDRED = 10_000; // 100 percent, in hundredths

const IMMEDIATE = ["receiver", "amount", "payerTaxId", "payerName", "expiration", "message"];
const DUE = [
  ...["receiver", "amount", "dueDate", "payerTaxId", "payerName", "validityDays"],
  ...["fineType", "fineValue", "interestType", "interestValue", "rebateType", "rebateValue"],
  ...["discountType", "discountValue", "discountDate", "message"],
];

/** Text as a JSON string. The fields have no control character, so only two characters need a backslash (R3). */
function quote(text: string): string {
  return `"${text.replace(/["\\]/gu, "\\$&")}"`;
}

/** An amount above zero in hundredths (R5), or undefined. */
function cents(text: string): number | undefined {
  const [, whole, places = ""] = MONEY.exec(text) ?? [];
  return whole === undefined ? undefined : Number(whole + places.padEnd(2, "0")) || undefined;
}

/** Hundredths with two places, in quotes. */
function money(value: number): string {
  const digits = String(value).padStart(3, "0");
  return `"${digits.slice(0, -2)}.${digits.slice(-2)}"`;
}

/** Reads the fields of a charge in the order of its type, and throws at the first wrong one. */
class Reader {
  private readonly given: Readonly<Record<string, unknown>>;
  private readonly fn: string;

  constructor(fn: string, declared: readonly string[], fields: unknown) {
    if (!isRecord(fields)) {
      throw badArgument(fn, "fields", "pixCharge.R3", "fields must be an object");
    }
    rejectUndeclared(fn, declared, fields);
    this.given = { ...fields };
    this.fn = fn;
  }

  bad(name: string, rule: string): BrasilInterfaceError {
    return badArgument(this.fn, name, `pixCharge.${rule}`, `bad ${name}`);
  }

  /** The text of a field, or undefined when it is absent. */
  optional(name: string): string | undefined {
    const value = this.given[name];
    if (isAbsent(value)) {
      return undefined;
    }
    if (typeof value !== "string") {
      throw this.bad(name, "R3");
    }
    return value;
  }

  required(name: string): string {
    const text = this.optional(name);
    if (text === undefined) {
      throw this.bad(name, "R3");
    }
    return text;
  }

  key(): string {
    const key = this.required("receiver");
    if (!pixKey.isValid(key)) {
      throw this.bad("receiver", "R4");
    }
    return quote(trimmed(key) as string);
  }

  positive(name: string, rule: string, text: string): number {
    const value = cents(text);
    if (value === undefined) {
      throw this.bad(name, rule);
    }
    return value;
  }

  /** A whole number of seconds or days, or `standard` when absent. */
  whole(name: string, rule: string, shape: RegExp, standard: number): number {
    const text = this.optional(name);
    if (text === undefined) {
      return standard;
    }
    if (!shape.test(text)) {
      throw this.bad(name, rule);
    }
    return Number(text);
  }

  text(name: string, rule: string, max: number, text: string): string {
    const length = [...text].length;
    if (length < 1 || length > max) {
      throw this.bad(name, rule);
    }
    if (CONTROL.test(text)) {
      throw this.bad(name, "R2");
    }
    return quote(text);
  }

  /** The `cpf` or `cnpj` member of the payer. */
  document(id: string): string {
    if (cpf.isValid(id)) {
      return `"cpf":"${cpf.parse(id)}"`;
    }
    if (cnpj.isValid(id)) {
      return `"cnpj":"${cnpj.parse(id)}"`;
    }
    throw this.bad("payerTaxId", "R6");
  }

  /** The `devedor` object, after a comma. */
  payer(document: string, name: string): string {
    return `,"devedor":{${document},"nome":${this.text("payerName", "R7", 200, name)}}`;
  }

  /** The `devedor` object of a charge that may have no payer. */
  optionalPayer(): string {
    const id = this.optional("payerTaxId");
    const document = id === undefined ? undefined : this.document(id);
    const name = this.optional("payerName");
    if (document === undefined && name === undefined) {
      return "";
    }
    if (document === undefined || name === undefined) {
      throw this.bad("payerName", "R7");
    }
    return this.payer(document, name);
  }

  /** The type and the value of a fine, interest, rebate or discount, or undefined when both are absent. */
  pair(name: string, rule: string, types: string): { type: string; value: number } | undefined {
    const type = this.optional(`${name}Type`);
    if (type !== undefined && !(type.length === 1 && types.includes(type))) {
      throw this.bad(`${name}Type`, rule);
    }
    const value = this.optional(`${name}Value`);
    if (type === undefined && value === undefined) {
      return undefined;
    }
    if (type === undefined || value === undefined) {
      throw this.bad(`${name}Value`, rule);
    }
    return { type, value: this.positive(`${name}Value`, rule, value) };
  }

  /** The closing fields, `chave` and `solicitacaoPagador`. */
  end(key: string): string {
    const text = this.optional("message");
    const message = text === undefined ? "" : this.text("message", "R9", 140, text);
    return `,"chave":${key}${message && `,"solicitacaoPagador":${message}`}}`;
  }
}

/** Whether the value can be the txid of a charge: 26 to 35 letters and digits (R1). Never throws because of the value. */
export function isValidTxid(value: string): boolean {
  return TXID.test(bounded(value) ?? "");
}

/**
 * Builds the JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob` of the Pix API (R3). It sends
 * nothing. Throws {@link BrasilInterfaceError} (`invalid_argument`) for the first field that is wrong, or for one the
 * record does not have.
 */
export function buildImmediate(fields: ImmediateChargeInput): string {
  const read = new Reader("pixCharge.buildImmediate", IMMEDIATE, fields);
  const key = read.key();
  const amount = read.positive("amount", "R5", read.required("amount"));
  const payer = read.optionalPayer();
  const seconds = read.whole("expiration", "R8", SECONDS, 86_400);
  if (seconds < 1 || seconds > MAX_SECONDS) {
    throw read.bad("expiration", "R8");
  }
  const start = `{"calendario":{"expiracao":${seconds}}${payer}`;
  return `${start},"valor":{"original":${money(amount)}}${read.end(key)}`;
}

/**
 * Builds the JSON body of a charge with a due date, for `PUT /cobv/{txid}` of the Pix API (R3). It sends nothing and
 * has no clock: the PSP refuses a due date in the past. The errors are those of {@link buildImmediate}.
 */
export function buildDue(fields: DueChargeInput): string {
  const read = new Reader("pixCharge.buildDue", DUE, fields);
  const key = read.key();
  const amount = read.positive("amount", "R5", read.required("amount"));
  const dueDate = read.required("dueDate");
  const due = parseDay(dueDate);
  if (due === undefined) {
    throw read.bad("dueDate", "R10");
  }
  const payer = read.payer(read.document(read.required("payerTaxId")), read.required("payerName"));
  const days = read.whole("validityDays", "R11", DAYS, 30);
  const fine = read.pair("fine", "R12", "12");
  const interest = read.pair("interest", "R13", "12345678");
  const rebate = read.pair("rebate", "R14", "12");
  if (rebate !== undefined && rebate.value >= (rebate.type === "1" ? amount : HUNDRED)) {
    throw read.bad("rebateValue", "R14");
  }
  const discount = read.pair("discount", "R15", "123456");
  if (
    discount !== undefined &&
    discount.value >= ("134".includes(discount.type) ? amount : HUNDRED)
  ) {
    throw read.bad("discountValue", "R15");
  }
  const until = read.optional("discountDate");
  const fixed = discount !== undefined && "12".includes(discount.type);
  const last = parseDay(until);
  if (fixed ? last === undefined || last > due : until !== undefined) {
    throw read.bad("discountDate", "R15");
  }
  let values = `"original":${money(amount)}`;
  for (const [name, pair] of Object.entries({ multa: fine, juros: interest, abatimento: rebate })) {
    if (pair !== undefined) {
      values += `,"${name}":{"modalidade":${pair.type},"valorPerc":${money(pair.value)}}`;
    }
  }
  if (discount !== undefined) {
    const value = `"valorPerc":${money(discount.value)}`;
    const how = fixed ? `"descontoDataFixa":[{"data":"${until}",${value}}]` : value;
    values += `,"desconto":{"modalidade":${discount.type},${how}}`;
  }
  const start = `{"calendario":{"dataDeVencimento":"${dueDate}","validadeAposVencimento":${days}}${payer}`;
  return `${start},"valor":{${values}}${read.end(key)}`;
}

/**
 * The last day a charge with a due date can be paid (R16). A due date that is not a business day moves to the next
 * one, `validityDays` calendar days are counted from it, and the last day moves the same way. `closedDays` lists the
 * holidays of the payer's city, which the library does not know. Pass `[]` for none.
 * Throws {@link BrasilInterfaceError}: `invalid_input` for a bad due date, `invalid_argument` for bad `validityDays`,
 * `closedDays` or options, `unsupported` for a UF whose holidays are on hold, `out_of_range` past 9999-12-31.
 */
export function getLastPaymentDate(
  dueDate: string,
  validityDays: number,
  closedDays: readonly string[],
  options?: GetLastPaymentDateOptions,
): string {
  const fn = "pixCharge.getLastPaymentDate";
  rejectUndeclared(fn, ["uf"], options);
  const calendar = new Calendar(rowsFor(fn, options?.uf, "pixCharge.R17"));
  if (!Number.isInteger(validityDays) || validityDays < 0) {
    throw badArgument(fn, "validityDays", "pixCharge.R18", "validityDays must be 0 or more");
  }
  const closed = new Set(
    Array.isArray(closedDays) ? Array.from(closedDays, parseDay) : [undefined],
  );
  if (closed.has(undefined)) {
    throw badArgument(fn, "closedDays", "pixCharge.R17", "closedDays must be a list of dates");
  }
  const due = parseDay(dueDate);
  if (due === undefined) {
    throw new BrasilInterfaceError("invalid_input", fn, `${fn}: the due date is not a real day`, {
      rule: "pixCharge.R18",
    });
  }
  function open(from: number): number {
    let day = from;
    while (inRange(day) && (!calendar.business(day) || closed.has(day))) {
      day += 1;
    }
    return day;
  }
  const last = open(open(due) + validityDays);
  if (!inRange(last)) {
    throw new BrasilInterfaceError("out_of_range", fn, `${fn}: the last day is after 9999-12-31`, {
      rule: "pixCharge.R19",
    });
  }
  return isoDate(last);
}
