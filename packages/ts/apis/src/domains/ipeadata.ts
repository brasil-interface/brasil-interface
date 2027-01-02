import { BrasilInterfaceApiError, badArgument, badInput } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { parseDay } from "../isoDate.js";
import { Item, mismatch, NUMBER_KEY } from "../reply.js";
import { trimmed, wellFormed, withinCap } from "../text.js";

/** Metadata of one IPEADATA series (ipeadata.R3). Missing keys raise `upstream`; `null` maps to `null`. */
export interface SeriesMetadata {
  readonly code: string;
  readonly name: string | null;
  readonly comment: string | null;
  readonly updatedAt: string | null;
  readonly base: string | null;
  readonly sourceAcronym: string | null;
  readonly sourceName: string | null;
  readonly sourceUrl: string | null;
  readonly frequency: string | null;
  readonly unit: string | null;
  readonly multiplier: string | null;
  readonly status: string | null;
  readonly themeCode: number;
  readonly countryCode: string | null;
  readonly numeric: boolean | null;
}

/** One observation of an IPEADATA time series (ipeadata.R4). */
export interface SeriesValue {
  readonly code: string;
  /** ISO date `YYYY-MM-DD` from `VALDATA`. */
  readonly date: string;
  /** Plain decimal text, or `null` when `VALVALOR` is null (DEC-530). */
  readonly value: string | null;
  readonly territoryLevel: string;
  readonly territoryCode: string;
}

const BASE_URL = "https://www.ipeadata.gov.br";
const API_PREFIX = "/api/odata4";
const INT32_MIN = -2_147_483_648;
const INT32_MAX = 2_147_483_647;
const MAX_EXP = 324;
const INT_TEXT = /^(?:0|-?[1-9][0-9]*)$/u;
const LEADING_ZEROS = /^0+/u;
const TRAILING_ZEROS = /(?<!0)0+$/u; // the lookbehind keeps a long run inside linear
const DECIMAL_TOKEN =
  /^(?<sign>-?)(?<int>[0-9]+)(?:\.(?<frac>[0-9]+))?(?:[eE](?<exp>[+-]?[0-9]+))?$/u;
const DATE_PREFIX = /^(?<day>[0-9]{4}-[0-9]{2}-[0-9]{2})(?:$|T)/u;

/** RFC 3986 percent-encoding of UTF-8 bytes outside unreserved ASCII chars (ipeadata.R2). */
function encodeValue(text: string): string {
  return encodeURIComponent(text).replace(
    /[!'()*]/gu,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

/** Series code after C-NORM-2 trim and cap check; case is kept as given (ipeadata.R1). */
function seriesCodeOf(fn: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, "seriesCode", "ipeadata.R1", "seriesCode is over 256 code points");
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badInput(fn, "seriesCode", "ipeadata.R1", "seriesCode is not valid text");
  }
  const text = trimmed(value);
  if (text === "") {
    throw badArgument(fn, "seriesCode", "ipeadata.R1", "seriesCode is empty");
  }
  return text;
}

function hasKey(record: Record<string, unknown>, name: string): boolean {
  return Object.hasOwn(record, name);
}

function requireKey(fn: string, record: Record<string, unknown>, name: string): unknown {
  if (!hasKey(record, name)) {
    throw mismatch(fn);
  }
  return record[name];
}

function optBool(fn: string, record: Record<string, unknown>, name: string): boolean | null {
  const value = requireKey(fn, record, name);
  if (value === null) {
    return null;
  }
  if (typeof value !== "boolean") {
    throw mismatch(fn);
  }
  return value;
}

function reqInt32(fn: string, item: Item, name: string): number {
  const text = item.decimal(name);
  if (!INT_TEXT.test(text)) {
    throw mismatch(fn);
  }
  const n = Number(text);
  if (!Number.isSafeInteger(n) || n < INT32_MIN || n > INT32_MAX) {
    throw mismatch(fn);
  }
  return n;
}

function numberToken(value: unknown): string | undefined {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return undefined;
  }
  const keys = Object.keys(value);
  const text = (value as Record<string, unknown>)[NUMBER_KEY];
  return keys.length === 1 && typeof text === "string" ? text : undefined;
}

function trimExpanded(out: string): string {
  const dot = out.indexOf(".");
  if (dot < 0) {
    return out.replace(LEADING_ZEROS, "") || "0";
  }
  const head = out.slice(0, dot).replace(LEADING_ZEROS, "") || "0";
  const tail = out.slice(dot + 1).replace(TRAILING_ZEROS, "");
  return tail === "" ? head : `${head}.${tail}`;
}

/** Expand a JSON number token (including e/E with |exp| <= 324) to plain decimal text (DEC-530). */
function plainDecimal(fn: string, value: unknown): string | null {
  if (value === null) {
    return null;
  }
  const raw = numberToken(value);
  const groups = raw === undefined ? undefined : DECIMAL_TOKEN.exec(raw)?.groups;
  if (groups === undefined) {
    throw mismatch(fn);
  }
  const sign = String(groups["sign"]);
  const intPart = String(groups["int"]);
  const fracPart = groups["frac"] ?? "";
  const expStr = groups["exp"];
  const exp = expStr === undefined ? 0 : Number.parseInt(expStr, 10);
  if (exp < -MAX_EXP || exp > MAX_EXP) {
    throw mismatch(fn);
  }
  const digits = intPart + fracPart;
  const point = intPart.length + exp;
  let expanded: string;
  if (point <= 0) {
    expanded = `0.${"0".repeat(-point)}${digits}`;
  } else if (point >= digits.length) {
    expanded = `${digits}${"0".repeat(point - digits.length)}`;
  } else {
    expanded = `${digits.slice(0, point)}.${digits.slice(point)}`;
  }
  const out = trimExpanded(expanded);
  return out === "0" ? "0" : `${sign}${out}`;
}

function isoDatePrefix(fn: string, value: unknown): string {
  if (typeof value !== "string") {
    throw mismatch(fn);
  }
  const day = DATE_PREFIX.exec(value)?.groups?.["day"];
  if (day === undefined || parseDay(day) === undefined) {
    throw mismatch(fn);
  }
  return day;
}

function metadataOf(fn: string, row: unknown): SeriesMetadata {
  const item = new Item(fn, row);
  const record = row as Record<string, unknown>;
  for (const key of [
    "SERCODIGO",
    "SERNOME",
    "SERCOMENTARIO",
    "SERATUALIZACAO",
    "BASNOME",
    "FNTSIGLA",
    "FNTNOME",
    "FNTURL",
    "PERNOME",
    "UNINOME",
    "MULNOME",
    "SERSTATUS",
    "TEMCODIGO",
    "PAICODIGO",
    "SERNUMERICA",
  ]) {
    requireKey(fn, record, key);
  }
  return {
    code: item.text("SERCODIGO"),
    name: item.optText("SERNOME"),
    comment: item.optText("SERCOMENTARIO"),
    updatedAt: item.optText("SERATUALIZACAO"),
    base: item.optText("BASNOME"),
    sourceAcronym: item.optText("FNTSIGLA"),
    sourceName: item.optText("FNTNOME"),
    sourceUrl: item.optText("FNTURL"),
    frequency: item.optText("PERNOME"),
    unit: item.optText("UNINOME"),
    multiplier: item.optText("MULNOME"),
    status: item.optText("SERSTATUS"),
    themeCode: reqInt32(fn, item, "TEMCODIGO"),
    countryCode: item.optText("PAICODIGO"),
    numeric: optBool(fn, record, "SERNUMERICA"),
  };
}

function seriesValueOf(fn: string, row: unknown): SeriesValue {
  const item = new Item(fn, row);
  const record = row as Record<string, unknown>;
  for (const key of ["SERCODIGO", "VALDATA", "VALVALOR", "NIVNOME", "TERCODIGO"]) {
    requireKey(fn, record, key);
  }
  return {
    code: item.text("SERCODIGO"),
    date: isoDatePrefix(fn, requireKey(fn, record, "VALDATA")),
    value: plainDecimal(fn, requireKey(fn, record, "VALVALOR")),
    territoryLevel: item.text("NIVNOME"),
    territoryCode: item.text("TERCODIGO"),
  };
}

async function fetchValueList(
  fn: string,
  path: string,
  client: ReturnType<typeof clientOf>,
): Promise<unknown[]> {
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "ipeadata.R6" });
  }
  const { value } = new Object(jsonOf(reply.text, true)) as { value?: unknown };
  if (!Array.isArray(value)) {
    throw mismatch(fn);
  }
  return value;
}

/**
 * Metadata of one IPEADATA series (`SERCODIGO`), or `null` when not found (ipeadata.R3, R5).
 * Throws {@link BrasilInterfaceApiError} on invalid options, invalid series code, or upstream errors.
 */
export async function getMetadata(
  seriesCode: string,
  options?: ClientOptions,
): Promise<SeriesMetadata | null> {
  const fn = "ipeadata.getMetadata";
  const client = clientOf(fn, BASE_URL, options);
  const code = encodeValue(seriesCodeOf(fn, seriesCode).replaceAll("'", "''"));
  const rows = await fetchValueList(fn, `${API_PREFIX}/Metadados('${code}')`, client);
  if (rows.length === 0) {
    return null;
  }
  if (rows.length !== 1) {
    throw mismatch(fn);
  }
  return metadataOf(fn, rows[0]);
}

/**
 * Every observation of one IPEADATA series (`SERCODIGO`), in service order (ipeadata.R4, R5).
 * An unknown series returns an empty list.
 */
export async function getValues(
  seriesCode: string,
  options?: ClientOptions,
): Promise<readonly SeriesValue[]> {
  const fn = "ipeadata.getValues";
  const client = clientOf(fn, BASE_URL, options);
  const code = encodeValue(seriesCodeOf(fn, seriesCode).replaceAll("'", "''"));
  const rows = await fetchValueList(fn, `${API_PREFIX}/ValoresSerie(SERCODIGO='${code}')`, client);
  return rows.map((row) => seriesValueOf(fn, row));
}
