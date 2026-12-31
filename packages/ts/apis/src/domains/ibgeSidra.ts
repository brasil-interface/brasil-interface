import { badArgument } from "../errors.js";
import { type ClientOptions, clientOf, getJson } from "../http.js";
import { mismatch } from "../reply.js";
import { trimmed, wellFormed, withinCap } from "../text.js";

/** One classification filter passed in `SidraQuery.classifications` (`ibgeSidra.R1`, `R2`). */
export interface SidraClassificationFilter {
  readonly id: string;
  readonly categories: string;
}

/** Input query for IBGE SIDRA aggregate tables (`ibgeSidra.R1`, `ibgeSidra.R2`). */
export interface SidraQuery {
  readonly table: string;
  readonly territoryLevel: string;
  readonly territory: string;
  readonly variable: string;
  readonly period: string;
  readonly classifications?: readonly SidraClassificationFilter[] | null;
}

/** One classification dimension returned on a SIDRA data row (`ibgeSidra.R4`). */
export interface SidraCategory {
  readonly classification: string;
  readonly code: string;
  readonly name: string;
}

/** One data row returned by IBGE SIDRA (`ibgeSidra.R4`, `ibgeSidra.R5`). */
export interface SidraValue {
  readonly levelCode: string;
  readonly levelName: string;
  readonly territoryCode: string;
  readonly territoryName: string;
  readonly variableCode: string;
  readonly variableName: string;
  readonly periodCode: string;
  readonly periodName: string;
  readonly unitCode: string | null;
  readonly unitName: string | null;
  readonly classifications: readonly SidraCategory[];
  /** Exact decimal text from `V`, or `null` when `V` is an IBGE conventional symbol. */
  readonly value: string | null;
  /** Meaning of an IBGE conventional symbol (`zero`, `not_applicable`, `not_available`, `suppressed`, `range`), or `null`. */
  readonly status: string | null;
  /** Range letter (`A`-`Z`, except `X`) when `status` is `"range"`, or `null`. */
  readonly rangeCode: string | null;
}

const FN = "ibgeSidra.query";
const BASE_URL = "https://apisidra.ibge.gov.br";
const MAX_CLASSIFICATIONS = 10;
const HEADER_NC = "Nível Territorial (Código)";
const HEADER_V = "Valor";
const ALLOWED_KEYS = new Set([
  "table",
  "territoryLevel",
  "territory",
  "variable",
  "period",
  "classifications",
]);
const FILTER_KEYS = new Set(["id", "categories"]);
const DIGITS = /^[0-9]+$/u;
const TERRITORY = /^(?:all|[0-9]+(?:[,-][0-9]+)*)$/u;
const VARIABLE = /^(?:all|allxp|[0-9]+(?:,[0-9]+)*)$/u;
const PERIOD = /^(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)$/u;
const DECIMAL = /^-?[0-9]+(?:\.[0-9]+)?$/u;
const RANGE_CODE = /^[A-WY-Z]$/u;
const DIM_NAME = /^D([0-9]+)N$/u;
const SPECIAL_MARKS: ReadonlyMap<string, string> = new Map([
  ["-", "zero"],
  ["..", "not_applicable"],
  ["...", "not_available"],
  ["X", "suppressed"],
]);

function checkText(field: string, value: unknown, pattern: RegExp): string {
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badArgument(FN, field, "ibgeSidra.R1", `${field} must be valid text`);
  }
  if (!withinCap(value)) {
    throw badArgument(FN, field, "ibgeSidra.R1", `${field} is over 256 code points`);
  }
  const text = trimmed(value);
  if (text === "") {
    throw badArgument(FN, field, "ibgeSidra.R1", `${field} is empty`);
  }
  if (!pattern.test(text)) {
    throw badArgument(FN, field, "ibgeSidra.R2", `${field} has an invalid SIDRA value`);
  }
  return text;
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function checkClassifications(raw: unknown): Array<{ id: string; categories: string }> {
  if (raw === undefined || raw === null) {
    return [];
  }
  if (!Array.isArray(raw)) {
    throw badArgument(FN, "classifications", "ibgeSidra.R1", "classifications must be a list");
  }
  if (raw.length > MAX_CLASSIFICATIONS) {
    throw badArgument(
      FN,
      "classifications",
      "ibgeSidra.R2",
      `classifications accepts at most ${MAX_CLASSIFICATIONS} entries`,
    );
  }
  return raw.map((item) => {
    if (!isObject(item)) {
      throw badArgument(FN, "classifications", "ibgeSidra.R1", "entry must be an object");
    }
    for (const key of Object.keys(item)) {
      if (!FILTER_KEYS.has(key)) {
        throw badArgument(FN, key, "C-OPT-1", `unknown field ${key}`);
      }
    }
    return {
      id: checkText("id", item["id"], DIGITS),
      categories: checkText("categories", item["categories"], TERRITORY),
    };
  });
}

function requiredString(row: Record<string, unknown>, key: string): string {
  const value = row[key];
  if (typeof value !== "string") {
    throw mismatch(FN);
  }
  return value;
}

function optionalString(row: Record<string, unknown>, key: string): string | null {
  const value = row[key];
  if (value === undefined || value === null) {
    return null;
  }
  if (typeof value !== "string") {
    throw mismatch(FN);
  }
  return value === "" ? null : value;
}

function readValue(row: Record<string, unknown>): {
  value: string | null;
  status: string | null;
  rangeCode: string | null;
} {
  const raw = requiredString(row, "V");
  const mark = SPECIAL_MARKS.get(raw);
  if (mark !== undefined) {
    return { value: null, status: mark, rangeCode: null };
  }
  if (RANGE_CODE.test(raw)) {
    return { value: null, status: "range", rangeCode: raw };
  }
  if (DECIMAL.test(raw)) {
    return { value: raw, status: null, rangeCode: null };
  }
  throw mismatch(FN);
}

function classificationSlots(header: Record<string, unknown>): Array<[number, string]> {
  const slots: Array<[number, string]> = [];
  for (const [key, value] of Object.entries(header)) {
    const match = DIM_NAME.exec(key);
    if (match === null) {
      continue;
    }
    const index = Number(match[1]);
    if (index < 4) {
      continue;
    }
    if (typeof value !== "string") {
      throw mismatch(FN);
    }
    slots.push([index, value]);
  }
  slots.sort((a, b) => a[0] - b[0]);
  return slots;
}

function rowOf(item: unknown, slots: readonly (readonly [number, string])[]): SidraValue {
  if (!isObject(item)) {
    throw mismatch(FN);
  }
  const { value, status, rangeCode } = readValue(item);
  const classifications = slots.map(([idx, label]) => ({
    classification: label,
    code: requiredString(item, `D${idx}C`),
    name: requiredString(item, `D${idx}N`),
  }));
  return {
    levelCode: requiredString(item, "NC"),
    levelName: requiredString(item, "NN"),
    territoryCode: requiredString(item, "D1C"),
    territoryName: requiredString(item, "D1N"),
    variableCode: requiredString(item, "D2C"),
    variableName: requiredString(item, "D2N"),
    periodCode: requiredString(item, "D3C"),
    periodName: requiredString(item, "D3N"),
    unitCode: optionalString(item, "MC"),
    unitName: optionalString(item, "MN"),
    classifications,
    value,
    status,
    rangeCode,
  };
}

function parseBody(body: unknown): SidraValue[] {
  if (!Array.isArray(body) || body.length === 0) {
    throw mismatch(FN);
  }
  const [header, ...rows] = body as unknown[];
  if (!isObject(header) || header["NC"] !== HEADER_NC || header["V"] !== HEADER_V) {
    throw mismatch(FN);
  }
  const slots = classificationSlots(header);
  return rows.map((row) => rowOf(row, slots));
}

/**
 * Queries an IBGE SIDRA aggregate table (`ibgeSidra.R1` to `R8`).
 * Exact decimal text is preserved; IBGE conventional symbols (`-`, `..`, `...`, `X`) become `value: null` with `status`.
 * The live API enforces a limit of 100,000 values per request and returns HTTP 400 (`invalid_input`) when exceeded.
 */
export async function query(
  input: SidraQuery,
  options?: ClientOptions,
): Promise<readonly SidraValue[]> {
  const client = clientOf(FN, BASE_URL, options);
  if (!isObject(input)) {
    throw badArgument(FN, "query", "ibgeSidra.R1", "query must be an object");
  }
  const record = input as unknown as Record<string, unknown>;
  for (const key of Object.keys(record)) {
    if (!ALLOWED_KEYS.has(key)) {
      throw badArgument(FN, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  const table = checkText("table", record["table"], DIGITS);
  const territoryLevel = checkText("territoryLevel", record["territoryLevel"], DIGITS);
  const territory = checkText("territory", record["territory"], TERRITORY);
  const variable = checkText("variable", record["variable"], VARIABLE);
  const period = checkText("period", record["period"], PERIOD);
  const classifications = checkClassifications(record["classifications"]);
  const encodedPeriod = period.replaceAll(" ", "%20");
  let path = `/values/t/${table}/n${territoryLevel}/${territory}/v/${variable}/p/${encodedPeriod}`;
  for (const { id, categories } of classifications) {
    path += `/c${id}/${categories}`;
  }
  const body = await getJson(client, path, { field: "query", rule: "ibgeSidra.R6" });
  return parseBody(body);
}
