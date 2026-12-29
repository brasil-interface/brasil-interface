import { badArgument, badInput, BrasilInterfaceApiError } from "../errors.js";
import { type Client, type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { Item, mismatch } from "../reply.js";
import { trimmed, withinCap, wellFormed } from "../text.js";

/** Report type for RREO and RGF queries (DEC-523). */
export type StatementType = "standard" | "simplified";

/** Periodicity for RGF queries (DEC-523). */
export type Periodicity = "quadrimestral" | "semestral";

/** Options of {@link getRreo} (siconfi.R4, siconfi.R7, siconfi.R9). */
export interface GetRreoOptions extends ClientOptions {
  readonly statementType?: StatementType;
  readonly annex?: string;
}

/** Options of {@link getRgf} (siconfi.R5, siconfi.R7, siconfi.R9). */
export interface GetRgfOptions extends ClientOptions {
  readonly periodicity?: Periodicity;
  readonly statementType?: StatementType;
  readonly annex?: string;
}

/** Options of {@link getDca} (siconfi.R6, siconfi.R7, siconfi.R9). */
export interface GetDcaOptions extends ClientOptions {
  readonly annex?: string;
}

/** One federative entity from SICONFI `/entes` (siconfi.R3). */
export interface SiconfiEntity {
  readonly ibgeCode: number;
  readonly name: string;
  readonly isCapital: boolean;
  readonly region: string;
  readonly uf: string | null;
  readonly sphere: string;
  readonly year: number;
  readonly population: number;
  readonly cnpj: string;
}

/** One row from SICONFI `/rreo` (siconfi.R4). */
export interface RreoEntry {
  readonly year: number;
  readonly statementType: string;
  readonly period: number;
  readonly periodicity: string;
  readonly institution: string;
  readonly ibgeCode: number;
  readonly uf: string;
  readonly population: number;
  readonly annex: string;
  readonly sphere: string;
  readonly label: string;
  readonly column: string;
  readonly accountCode: string;
  readonly account: string;
  readonly value: string;
}

/** One row from SICONFI `/rgf` (siconfi.R5). */
export interface RgfEntry {
  readonly year: number;
  readonly period: number;
  readonly periodicity: string;
  readonly institution: string;
  readonly ibgeCode: number;
  readonly uf: string;
  readonly power: string;
  readonly population: number;
  readonly annex: string;
  readonly sphere: string;
  readonly label: string;
  readonly column: string;
  readonly accountCode: string;
  readonly account: string;
  readonly value: string;
}

/** One row from SICONFI `/dca` (siconfi.R6). */
export interface DcaEntry {
  readonly year: number;
  readonly institution: string;
  readonly ibgeCode: number;
  readonly uf: string;
  readonly annex: string;
  readonly label: string;
  readonly column: string;
  readonly accountCode: string;
  readonly account: string;
  readonly value: string;
  readonly population: number;
}

const BASE_URL = "https://apidatalake.tesouro.gov.br";
const PREFIX = "/ords/siconfi/tt";
const MAX_PAGES = 20;
const YEAR_MIN = 1;
const YEAR_MAX = 9999;
const ENTITY_MIN = 1;
const ENTITY_MAX = 9_999_999;
const WHOLE = /^[0-9]+$/u;
const POWERS = new Set(["E", "L", "J", "M", "D"]);
const RREO_STATEMENTS: Record<StatementType, string> = {
  standard: "RREO",
  simplified: "RREO Simplificado",
};
const RGF_STATEMENTS: Record<StatementType, string> = {
  standard: "RGF",
  simplified: "RGF Simplificado",
};
const PERIODICITIES: Record<Periodicity, string> = {
  quadrimestral: "Q",
  semestral: "S",
};

function encodeValue(text: string): string {
  return encodeURIComponent(text).replace(
    /[!'()*]/gu,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

function upstream(fn: string, rule: string, message: string): BrasilInterfaceApiError {
  return new BrasilInterfaceApiError("upstream", fn, `${fn}: ${message}`, { rule });
}

function wholeArg(
  fn: string,
  field: string,
  rule: string,
  value: unknown,
  min: number,
  max: number,
): number {
  if (typeof value !== "number" || !Number.isInteger(value)) {
    throw badInput(fn, field, rule, `${field} must be an integer`);
  }
  if (value < min || value > max) {
    throw badArgument(fn, field, rule, `${field} must be between ${min} and ${max}`);
  }
  return value;
}

function powerArg(fn: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, "power", "siconfi.R5", "power is over 256 code points");
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badInput(fn, "power", "siconfi.R5", "power is not valid text");
  }
  const text = trimmed(value);
  if (text.length !== 1) {
    throw badArgument(fn, "power", "siconfi.R5", "power must be E, L, J, M or D");
  }
  const upper = text.toUpperCase();
  if (!POWERS.has(upper)) {
    throw badArgument(fn, "power", "siconfi.R5", "power must be E, L, J, M or D");
  }
  return upper;
}

function annexOpt(fn: string, value: unknown): string | undefined {
  if (value === undefined || value === null) {
    return undefined;
  }
  if (!withinCap(value)) {
    throw badArgument(fn, "annex", "siconfi.R7", "annex is over 256 code points");
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badArgument(fn, "annex", "siconfi.R7", "annex must be valid text");
  }
  const text = trimmed(value);
  if (text === "") {
    throw badArgument(fn, "annex", "siconfi.R7", "annex is empty");
  }
  return text;
}

function choiceOpt<T extends string>(
  fn: string,
  field: string,
  rule: string,
  value: unknown,
  fallback: T,
  allowed: Record<T, string>,
): T {
  if (value === undefined || value === null) {
    return fallback;
  }
  if (typeof value !== "string" || !Object.hasOwn(allowed, value)) {
    throw badArgument(fn, field, rule, `invalid ${field}`);
  }
  return value as T;
}

function wholeOf(fn: string, item: Item, name: string): number {
  const text = item.decimal(name);
  if (!WHOLE.test(text) || Number(text) > Number.MAX_SAFE_INTEGER) {
    throw mismatch(fn);
  }
  return Number(text);
}

function capitalOf(fn: string, raw: string): boolean {
  const text = trimmed(raw);
  if (text === "1") {
    return true;
  }
  if (text === "0") {
    return false;
  }
  throw upstream(fn, "siconfi.R3", "invalid capital flag");
}

function entityOf(fn: string, row: unknown): SiconfiEntity {
  const item = new Item(fn, row);
  return {
    ibgeCode: wholeOf(fn, item, "cod_ibge"),
    name: item.text("ente"),
    isCapital: capitalOf(fn, item.text("capital")),
    region: item.text("regiao"),
    uf: item.optText("uf"),
    sphere: item.text("esfera"),
    year: wholeOf(fn, item, "exercicio"),
    population: wholeOf(fn, item, "populacao"),
    cnpj: item.text("cnpj"),
  };
}

function rreoOf(fn: string, row: unknown): RreoEntry {
  const item = new Item(fn, row);
  return {
    year: wholeOf(fn, item, "exercicio"),
    statementType: item.text("demonstrativo"),
    period: wholeOf(fn, item, "periodo"),
    periodicity: item.text("periodicidade"),
    institution: item.text("instituicao"),
    ibgeCode: wholeOf(fn, item, "cod_ibge"),
    uf: item.text("uf"),
    population: wholeOf(fn, item, "populacao"),
    annex: item.text("anexo"),
    sphere: item.text("esfera"),
    label: item.text("rotulo"),
    column: item.text("coluna"),
    accountCode: item.text("cod_conta"),
    account: item.text("conta"),
    value: item.decimal("valor"),
  };
}

function rgfOf(fn: string, row: unknown): RgfEntry {
  const item = new Item(fn, row);
  return {
    year: wholeOf(fn, item, "exercicio"),
    period: wholeOf(fn, item, "periodo"),
    periodicity: item.text("periodicidade"),
    institution: item.text("instituicao"),
    ibgeCode: wholeOf(fn, item, "cod_ibge"),
    uf: item.text("uf"),
    power: item.text("co_poder"),
    population: wholeOf(fn, item, "populacao"),
    annex: item.text("anexo"),
    sphere: item.text("esfera"),
    label: item.text("rotulo"),
    column: item.text("coluna"),
    accountCode: item.text("cod_conta"),
    account: item.text("conta"),
    value: item.decimal("valor"),
  };
}

function dcaOf(fn: string, row: unknown): DcaEntry {
  const item = new Item(fn, row);
  return {
    year: wholeOf(fn, item, "exercicio"),
    institution: item.text("instituicao"),
    ibgeCode: wholeOf(fn, item, "cod_ibge"),
    uf: item.text("uf"),
    annex: item.text("anexo"),
    label: item.text("rotulo"),
    column: item.text("coluna"),
    accountCode: item.text("cod_conta"),
    account: item.text("conta"),
    value: item.decimal("valor"),
    population: wholeOf(fn, item, "populacao"),
  };
}

async function fetchAll(fn: string, client: Client, path: string): Promise<unknown[]> {
  const out: unknown[] = [];
  let offset = 0;
  const sep = path.includes("?") ? "&" : "?";
  for (let page = 0; page < MAX_PAGES; page += 1) {
    const pagePath = offset === 0 ? path : `${path}${sep}offset=${offset}`;
    const reply = await get(client, pagePath);
    if (reply.status === 404) {
      throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "siconfi.R9" });
    }
    const parsed = jsonOf(reply.text, true);
    if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
      throw upstream(fn, "siconfi.R2", "reply is not an object");
    }
    const { items, hasMore } = parsed as { items?: unknown; hasMore?: unknown };
    if (!Array.isArray(items) || typeof hasMore !== "boolean") {
      throw upstream(fn, "siconfi.R2", "reply missing items or hasMore");
    }
    if (hasMore && items.length === 0) {
      throw upstream(fn, "siconfi.R2", "empty page with hasMore=true");
    }
    for (const row of items) {
      out.push(row);
    }
    if (!hasMore) {
      return out;
    }
    offset += items.length;
  }
  throw upstream(fn, "siconfi.R2", "too many pages");
}

/** Lists all federative entities registered in SICONFI (`/entes`). */
export async function listEntities(options?: ClientOptions): Promise<readonly SiconfiEntity[]> {
  const fn = "siconfi.listEntities";
  const client = clientOf(fn, BASE_URL, options);
  const rows = await fetchAll(fn, client, `${PREFIX}/entes`);
  return rows.map((row) => entityOf(fn, row));
}

function splitOptions(fn: string, options: unknown): Record<string, unknown> {
  const given: unknown = options ?? {};
  if (Object.prototype.toString.call(given) !== "[object Object]") {
    throw badArgument(fn, "options", "C-OPT-1", "options must be an object");
  }
  return given as Record<string, unknown>;
}

/** Queries rows from the Summary Budget Execution Report (`/rreo`). */
export async function getRreo(
  year: number,
  period: number,
  entityCode: number,
  options?: GetRreoOptions,
): Promise<readonly RreoEntry[]> {
  const fn = "siconfi.getRreo";
  const { statementType: rawStmt, annex: rawAnnex, ...rest } = splitOptions(fn, options);
  const client = clientOf(fn, BASE_URL, rest);
  const stmt = choiceOpt(fn, "statementType", "siconfi.R4", rawStmt, "standard", RREO_STATEMENTS);
  const annex = annexOpt(fn, rawAnnex);
  const y = wholeArg(fn, "year", "siconfi.R4", year, YEAR_MIN, YEAR_MAX);
  const p = wholeArg(fn, "period", "siconfi.R4", period, 1, 6);
  const e = wholeArg(fn, "entityCode", "siconfi.R4", entityCode, ENTITY_MIN, ENTITY_MAX);
  let path = `${PREFIX}/rreo?an_exercicio=${y}&nr_periodo=${p}&co_tipo_demonstrativo=${encodeValue(RREO_STATEMENTS[stmt])}&id_ente=${e}`;
  if (annex !== undefined) {
    path += `&no_anexo=${encodeValue(annex)}`;
  }
  const rows = await fetchAll(fn, client, path);
  return rows.map((row) => rreoOf(fn, row));
}

/** Queries rows from the Fiscal Management Report (`/rgf`). */
export async function getRgf(
  year: number,
  period: number,
  entityCode: number,
  power: string,
  options?: GetRgfOptions,
): Promise<readonly RgfEntry[]> {
  const fn = "siconfi.getRgf";
  const {
    periodicity: rawPeriodicity,
    statementType: rawStmt,
    annex: rawAnnex,
    ...rest
  } = splitOptions(fn, options);
  const client = clientOf(fn, BASE_URL, rest);
  const periodicity = choiceOpt(
    fn,
    "periodicity",
    "siconfi.R5",
    rawPeriodicity,
    "quadrimestral",
    PERIODICITIES,
  );
  const stmt = choiceOpt(fn, "statementType", "siconfi.R5", rawStmt, "standard", RGF_STATEMENTS);
  const annex = annexOpt(fn, rawAnnex);
  const y = wholeArg(fn, "year", "siconfi.R5", year, YEAR_MIN, YEAR_MAX);
  const periodMax = periodicity === "quadrimestral" ? 3 : 2;
  const p = wholeArg(fn, "period", "siconfi.R5", period, 1, periodMax);
  const e = wholeArg(fn, "entityCode", "siconfi.R5", entityCode, ENTITY_MIN, ENTITY_MAX);
  const pw = powerArg(fn, power);
  let path = `${PREFIX}/rgf?an_exercicio=${y}&in_periodicidade=${PERIODICITIES[periodicity]}&nr_periodo=${p}&co_tipo_demonstrativo=${encodeValue(RGF_STATEMENTS[stmt])}&co_poder=${pw}&id_ente=${e}`;
  if (annex !== undefined) {
    path += `&no_anexo=${encodeValue(annex)}`;
  }
  const rows = await fetchAll(fn, client, path);
  return rows.map((row) => rgfOf(fn, row));
}

/** Queries rows from the Annual Accounts Statement (`/dca`). */
export async function getDca(
  year: number,
  entityCode: number,
  options?: GetDcaOptions,
): Promise<readonly DcaEntry[]> {
  const fn = "siconfi.getDca";
  const { annex: rawAnnex, ...rest } = splitOptions(fn, options);
  const client = clientOf(fn, BASE_URL, rest);
  const annex = annexOpt(fn, rawAnnex);
  const y = wholeArg(fn, "year", "siconfi.R6", year, YEAR_MIN, YEAR_MAX);
  const e = wholeArg(fn, "entityCode", "siconfi.R6", entityCode, ENTITY_MIN, ENTITY_MAX);
  let path = `${PREFIX}/dca?an_exercicio=${y}&id_ente=${e}`;
  if (annex !== undefined) {
    path += `&no_anexo=${encodeValue(annex)}`;
  }
  const rows = await fetchAll(fn, client, path);
  return rows.map((row) => dcaOf(fn, row));
}
