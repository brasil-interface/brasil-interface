import { BrasilInterfaceApiError, badArgument, badInput } from "../errors.js";
import { type Client, type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { Item, mismatch } from "../reply.js";
import { trimmed, wellFormed, withinCap } from "../text.js";
import type {
  DcaEntry,
  DcaQuery,
  Periodicity,
  RgfEntry,
  RgfQuery,
  RreoEntry,
  RreoQuery,
  SiconfiEntity,
  StatementType,
} from "./siconfiTypes.js";

export type {
  DcaEntry,
  DcaQuery,
  Periodicity,
  RgfEntry,
  RgfQuery,
  RreoEntry,
  RreoQuery,
  SiconfiEntity,
  StatementType,
} from "./siconfiTypes.js";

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

interface WholeSpec {
  readonly fn: string;
  readonly field: string;
  readonly rule: string;
  readonly min: number;
  readonly max: number;
}

interface ChoiceSpec<T extends string> {
  readonly fn: string;
  readonly field: string;
  readonly rule: string;
  readonly fallback: T;
  readonly allowed: Record<T, string>;
}

function encodeValue(text: string): string {
  return encodeURIComponent(text).replace(
    /[!'()*]/gu,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

function upstream(fn: string, rule: string, message: string): BrasilInterfaceApiError {
  return new BrasilInterfaceApiError("upstream", fn, `${fn}: ${message}`, { rule });
}

function wholeArg(spec: WholeSpec, value: unknown): number {
  if (typeof value !== "number" || !Number.isInteger(value)) {
    throw badInput(spec.fn, spec.field, spec.rule, `${spec.field} must be an integer`);
  }
  if (value < spec.min || value > spec.max) {
    throw badArgument(
      spec.fn,
      spec.field,
      spec.rule,
      `${spec.field} must be between ${spec.min} and ${spec.max}`,
    );
  }
  return value;
}

function powerArg(fn: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, "power", "siconfi.R5", "power is over 256 code points");
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badArgument(fn, "power", "siconfi.R5", "power is not valid text");
  }
  const text = trimmed(value);
  const upper = text.toUpperCase();
  if (text.length !== 1 || !POWERS.has(upper)) {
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

function choiceOpt<T extends string>(spec: ChoiceSpec<T>, value: unknown): T {
  if (value === undefined || value === null) {
    return spec.fallback;
  }
  if (typeof value !== "string" || !Object.hasOwn(spec.allowed, value)) {
    throw badArgument(spec.fn, spec.field, spec.rule, `invalid ${spec.field}`);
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

async function fetchPage(
  fn: string,
  client: Client,
  pagePath: string,
): Promise<{ items: unknown[]; hasMore: boolean }> {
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
  return { items, hasMore };
}

async function fetchPages(
  state: { fn: string; client: Client; path: string; sep: string },
  offset: number,
  page: number,
  acc: unknown[],
): Promise<unknown[]> {
  if (page >= MAX_PAGES) {
    throw upstream(state.fn, "siconfi.R2", "too many pages");
  }
  const pagePath = offset === 0 ? state.path : `${state.path}${state.sep}offset=${offset}`;
  const { items, hasMore } = await fetchPage(state.fn, state.client, pagePath);
  acc.push(...items);
  if (!hasMore) {
    return acc;
  }
  return fetchPages(state, offset + items.length, page + 1, acc);
}

function fetchAll(fn: string, client: Client, path: string): Promise<unknown[]> {
  return fetchPages({ fn, client, path, sep: path.includes("?") ? "&" : "?" }, 0, 0, []);
}

const RREO_KEYS = new Set(["year", "period", "entityCode", "statementType", "annex"]);
const RGF_KEYS = new Set([
  "year",
  "period",
  "entityCode",
  "power",
  "periodicity",
  "statementType",
  "annex",
]);
const DCA_KEYS = new Set(["year", "entityCode", "annex"]);

function readQuery<T>(fn: string, rule: string, query: unknown, keys: Set<string>): T {
  if (Object.prototype.toString.call(query) !== "[object Object]") {
    throw badArgument(fn, "query", rule, "query must be an object");
  }
  const obj = query as Record<string, unknown>;
  for (const key of Object.keys(obj)) {
    if (!keys.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  return obj as T;
}

/** Lists all federative entities registered in SICONFI (`/entes`). */
export async function listEntities(options?: ClientOptions): Promise<readonly SiconfiEntity[]> {
  const fn = "siconfi.listEntities";
  const client = clientOf(fn, BASE_URL, options);
  const rows = await fetchAll(fn, client, `${PREFIX}/entes`);
  return rows.map((row) => entityOf(fn, row));
}

/** Queries rows from the Summary Budget Execution Report (`/rreo`). */
export async function getRreo(
  query: RreoQuery,
  options?: ClientOptions,
): Promise<readonly RreoEntry[]> {
  const fn = "siconfi.getRreo";
  const client = clientOf(fn, BASE_URL, options);
  const q = readQuery<RreoQuery>(fn, "siconfi.R4", query, RREO_KEYS);
  const y = wholeArg(
    { fn, field: "year", rule: "siconfi.R4", min: YEAR_MIN, max: YEAR_MAX },
    q.year,
  );
  const p = wholeArg({ fn, field: "period", rule: "siconfi.R4", min: 1, max: 6 }, q.period);
  const e = wholeArg(
    { fn, field: "entityCode", rule: "siconfi.R4", min: ENTITY_MIN, max: ENTITY_MAX },
    q.entityCode,
  );
  const stmt = choiceOpt(
    {
      fn,
      field: "statementType",
      rule: "siconfi.R4",
      fallback: "standard",
      allowed: RREO_STATEMENTS,
    },
    q.statementType,
  );
  const annex = annexOpt(fn, q.annex);
  let path = `${PREFIX}/rreo?an_exercicio=${y}&nr_periodo=${p}&co_tipo_demonstrativo=${encodeValue(RREO_STATEMENTS[stmt])}&id_ente=${e}`;
  if (annex !== undefined) {
    path += `&no_anexo=${encodeValue(annex)}`;
  }
  const rows = await fetchAll(fn, client, path);
  return rows.map((row) => rreoOf(fn, row));
}

/** Queries rows from the Fiscal Management Report (`/rgf`). */
export async function getRgf(
  query: RgfQuery,
  options?: ClientOptions,
): Promise<readonly RgfEntry[]> {
  const fn = "siconfi.getRgf";
  const client = clientOf(fn, BASE_URL, options);
  const q = readQuery<RgfQuery>(fn, "siconfi.R5", query, RGF_KEYS);
  const periodicity = choiceOpt(
    {
      fn,
      field: "periodicity",
      rule: "siconfi.R5",
      fallback: "quadrimestral",
      allowed: PERIODICITIES,
    },
    q.periodicity,
  );
  const y = wholeArg(
    { fn, field: "year", rule: "siconfi.R5", min: YEAR_MIN, max: YEAR_MAX },
    q.year,
  );
  const max = periodicity === "quadrimestral" ? 3 : 2;
  const p = wholeArg({ fn, field: "period", rule: "siconfi.R5", min: 1, max }, q.period);
  const e = wholeArg(
    { fn, field: "entityCode", rule: "siconfi.R5", min: ENTITY_MIN, max: ENTITY_MAX },
    q.entityCode,
  );
  const pw = powerArg(fn, q.power);
  const stmt = choiceOpt(
    {
      fn,
      field: "statementType",
      rule: "siconfi.R5",
      fallback: "standard",
      allowed: RGF_STATEMENTS,
    },
    q.statementType,
  );
  const annex = annexOpt(fn, q.annex);
  let path = `${PREFIX}/rgf?an_exercicio=${y}&in_periodicidade=${PERIODICITIES[periodicity]}&nr_periodo=${p}&co_tipo_demonstrativo=${encodeValue(RGF_STATEMENTS[stmt])}&co_poder=${pw}&id_ente=${e}`;
  if (annex !== undefined) {
    path += `&no_anexo=${encodeValue(annex)}`;
  }
  const rows = await fetchAll(fn, client, path);
  return rows.map((row) => rgfOf(fn, row));
}

/** Queries rows from the Annual Accounts Statement (`/dca`). */
export async function getDca(
  query: DcaQuery,
  options?: ClientOptions,
): Promise<readonly DcaEntry[]> {
  const fn = "siconfi.getDca";
  const client = clientOf(fn, BASE_URL, options);
  const q = readQuery<DcaQuery>(fn, "siconfi.R6", query, DCA_KEYS);
  const y = wholeArg(
    { fn, field: "year", rule: "siconfi.R6", min: YEAR_MIN, max: YEAR_MAX },
    q.year,
  );
  const e = wholeArg(
    { fn, field: "entityCode", rule: "siconfi.R6", min: ENTITY_MIN, max: ENTITY_MAX },
    q.entityCode,
  );
  const annex = annexOpt(fn, q.annex);
  let path = `${PREFIX}/dca?an_exercicio=${y}&id_ente=${e}`;
  if (annex !== undefined) {
    path += `&no_anexo=${encodeValue(annex)}`;
  }
  const rows = await fetchAll(fn, client, path);
  return rows.map((row) => dcaOf(fn, row));
}
