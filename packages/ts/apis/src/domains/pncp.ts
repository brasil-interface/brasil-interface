import { badArgument, badInput, BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { isoDate, parseDay } from "../isoDate.js";
import { Item, mismatch, NUMBER_KEY } from "../reply.js";
import { textOf, trimmed, withinCap } from "../text.js";

/** Query parameters for {@link listTenders} (pncp.R2). */
export interface TenderQuery {
  /** Publication start date as ISO `YYYY-MM-DD`. */
  readonly startDate: string;
  /** Publication end date as ISO `YYYY-MM-DD` (must be >= `startDate`). */
  readonly endDate: string;
  /** PNCP procurement modality code (`1` to `9999`). */
  readonly modality: number;
  /** 1-based page number (defaults to `1`). */
  readonly page?: number | null;
}

/** Public procurement notice summary returned by {@link listTenders} (pncp.R4). */
export interface Tender {
  readonly controlNumber: string;
  readonly purchaseNumber: string;
  readonly year: number;
  readonly process: string | null;
  readonly organCnpj: string;
  readonly organName: string;
  readonly unitName: string;
  readonly municipality: string;
  readonly uf: string;
  readonly modalityId: number;
  readonly modalityName: string;
  readonly status: string;
  readonly description: string;
  readonly estimatedTotal: string | null;
  readonly publishedAt: string;
}

/** One page of {@link Tender} notices (pncp.R4). */
export interface TenderPage {
  readonly items: readonly Tender[];
  readonly hasMore: boolean;
}

/** Public government organ metadata returned by {@link getOrgan} (pncp.R6). */
export interface Organ {
  readonly cnpj: string;
  readonly legalName: string;
  readonly tradeName: string | null;
  readonly legalNatureCode: string | null;
  readonly legalNature: string | null;
  readonly sphere: string | null;
  readonly power: string | null;
  readonly status: string | null;
  readonly active: boolean;
  readonly validated: boolean;
}

const BASE_URL = "https://pncp.gov.br";
const PAGE_SIZE = 10;
const MODALITY_MAX = 9999;
const QUERY_KEYS = new Set(["startDate", "endDate", "modality", "page"]);
const CNPJ_SEPS = /[./\- ]/gu;
const CNPJ_DIGITS = /^[0-9A-Za-z]{12}[0-9]{2}$/u;
const WHOLE_TEXT = /^[0-9]+$/u;
const ISO_DAY = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/u;

/** True if `value` is a plain JSON object (not null or array). */
function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/** Validates an ISO `YYYY-MM-DD` date field inside `TenderQuery` (pncp.R2). */
function queryDate(fn: string, field: string, value: unknown): number {
  if (typeof value !== "string") {
    throw badArgument(fn, field, "pncp.R2", `${field} must be a string`);
  }
  if (!ISO_DAY.test(value)) {
    throw badInput(fn, field, "pncp.R2", `${field} is not an ISO date`);
  }
  const day = parseDay(value);
  if (day === undefined) {
    throw badInput(fn, field, "pncp.R2", `${field} is not an ISO date`);
  }
  return day;
}

/** Validates an integer query field inside `[1, max]` (pncp.R2). */
function queryInt(field: string, value: unknown, max: number): number {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1 || value > max) {
    throw badArgument(
      "pncp.listTenders",
      field,
      "pncp.R2",
      `${field} must be an integer in [1, ${max}]`,
    );
  }
  return value;
}

/** Validates `TenderQuery` and returns normalized values (pncp.R2, pncp.R9). */
function queryOf(fn: string, raw: unknown): [string, string, number, number] {
  if (!isRecord(raw)) {
    throw badArgument(fn, "query", "pncp.R2", "query must be an object");
  }
  for (const key of Object.keys(raw)) {
    if (!QUERY_KEYS.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  const start = queryDate(fn, "startDate", raw["startDate"]);
  const end = queryDate(fn, "endDate", raw["endDate"]);
  const modality = queryInt("modality", raw["modality"], MODALITY_MAX);
  const pageRaw = raw["page"];
  const page =
    pageRaw === undefined || pageRaw === null
      ? 1
      : queryInt("page", pageRaw, Number.MAX_SAFE_INTEGER);
  if (start > end) {
    throw badArgument(fn, "endDate", "pncp.R2", "endDate must be on or after startDate");
  }
  return [isoDate(start).replaceAll("-", ""), isoDate(end).replaceAll("-", ""), modality, page];
}

/** Normalizes and validates a 14-character numeric or alphanumeric CNPJ (pncp.R5, DEC-554). */
function cnpjOf(fn: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, "cnpj", "pncp.R5", "cnpj is over 256 code points");
  }
  const digits = trimmed(textOf(fn, "cnpj", "pncp.R5", value)).replace(CNPJ_SEPS, "");
  if (!CNPJ_DIGITS.test(digits)) {
    throw badArgument(
      fn,
      "cnpj",
      "pncp.R5",
      "cnpj must be 12 alphanumeric characters and 2 digits",
    );
  }
  return digits.toUpperCase();
}

/** Reads a non-negative safe integer from a `jsonOf(..., true)` value. */
function wholeOf(fn: string, value: unknown): number {
  if (!isRecord(value)) {
    throw mismatch(fn);
  }
  const text = value[NUMBER_KEY];
  if (Object.keys(value).length !== 1 || typeof text !== "string" || !WHOLE_TEXT.test(text)) {
    throw mismatch(fn);
  }
  const num = Number(text);
  if (!Number.isSafeInteger(num)) {
    throw mismatch(fn);
  }
  return num;
}

/** Reads a required boolean field from a reply object. */
function boolOf(fn: string, row: Record<string, unknown>, key: string): boolean {
  const value = row[key];
  if (typeof value !== "boolean") {
    throw mismatch(fn);
  }
  return value;
}

/** Reads an optional text field where missing or null yields `null` (pncp.R4, pncp.R6). */
function optStr(row: Record<string, unknown>, item: Item, key: string): string | null {
  return !(key in row) || row[key] === null ? null : item.text(key);
}

/** Reads one `Tender` from a `jsonOf(..., true)` row object (pncp.R4). */
function tenderOf(fn: string, value: unknown): Tender {
  if (!isRecord(value)) {
    throw mismatch(fn);
  }
  const item = new Item(fn, value);
  const organ = item.item("orgaoEntidade");
  const unit = item.item("unidadeOrgao");
  const estimated =
    !("valorTotalEstimado" in value) || value["valorTotalEstimado"] === null
      ? null
      : item.decimal("valorTotalEstimado");
  return {
    controlNumber: item.text("numeroControlePNCP"),
    purchaseNumber: item.text("numeroCompra"),
    year: wholeOf(fn, value["anoCompra"]),
    process: optStr(value, item, "processo"),
    organCnpj: organ.text("cnpj"),
    organName: organ.text("razaoSocial"),
    unitName: unit.text("nomeUnidade"),
    municipality: unit.text("municipioNome"),
    uf: unit.text("ufSigla"),
    modalityId: wholeOf(fn, value["modalidadeId"]),
    modalityName: item.text("modalidadeNome"),
    status: item.text("situacaoCompraNome"),
    description: item.text("objetoCompra"),
    estimatedTotal: estimated,
    publishedAt: item.text("dataPublicacaoPncp"),
  };
}

/** Computes `hasMore` from `paginasRestantes` or `numeroPagina < totalPaginas` (pncp.R4). */
function hasMoreOf(fn: string, body: Record<string, unknown>): boolean {
  if ("paginasRestantes" in body && body["paginasRestantes"] !== null) {
    return wholeOf(fn, body["paginasRestantes"]) > 0;
  }
  if ("numeroPagina" in body && "totalPaginas" in body) {
    return wholeOf(fn, body["numeroPagina"]) < wholeOf(fn, body["totalPaginas"]);
  }
  throw mismatch(fn);
}

/**
 * Lists one page of public procurement notices published on PNCP (pncp.R1 to pncp.R4).
 *
 * Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code was copied.
 */
export async function listTenders(
  query: TenderQuery,
  options?: ClientOptions,
): Promise<TenderPage> {
  const fn = "pncp.listTenders";
  const client = clientOf(fn, BASE_URL, options);
  const [start, end, modality, page] = queryOf(fn, query);
  const path =
    "/api/consulta/v1/contratacoes/publicacao" +
    `?dataInicial=${start}&dataFinal=${end}&codigoModalidadeContratacao=${modality}` +
    `&pagina=${page}&tamanhoPagina=${PAGE_SIZE}`;
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "pncp.R7" });
  }
  if (reply.status === 204) {
    return { items: [], hasMore: false };
  }
  const body = jsonOf(reply.text, true);
  if (!isRecord(body) || !Array.isArray(body["data"])) {
    throw mismatch(fn);
  }
  return {
    items: body["data"].map((row) => tenderOf(fn, row)),
    hasMore: hasMoreOf(fn, body),
  };
}

/**
 * Looks up public metadata for a government organ by CNPJ on PNCP, or `null` when not found (pncp.R5, pncp.R6).
 *
 * Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code was copied.
 */
export async function getOrgan(cnpj: string, options?: ClientOptions): Promise<Organ | null> {
  const fn = "pncp.getOrgan";
  const client = clientOf(fn, BASE_URL, options);
  const digits = cnpjOf(fn, cnpj);
  const reply = await get(client, `/api/pncp/v1/orgaos/${digits}`, {
    field: "cnpj",
    rule: "pncp.R5",
  });
  if (reply.status === 404) {
    return null;
  }
  const body = jsonOf(reply.text);
  if (!isRecord(body)) {
    throw mismatch(fn);
  }
  const item = new Item(fn, body);
  return {
    cnpj: item.text("cnpj"),
    legalName: item.text("razaoSocial"),
    tradeName: optStr(body, item, "nomeFantasia"),
    legalNatureCode: optStr(body, item, "codigoNaturezaJuridica"),
    legalNature: optStr(body, item, "descricaoNaturezaJuridica"),
    sphere: optStr(body, item, "esferaId"),
    power: optStr(body, item, "poderId"),
    status: optStr(body, item, "situacaoCadastral"),
    active: boolOf(fn, body, "statusAtivo"),
    validated: boolOf(fn, body, "validado"),
  };
}
