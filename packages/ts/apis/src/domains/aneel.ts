import { badArgument, badInput, BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { parseDay } from "../isoDate.js";
import { Item, mismatch } from "../reply.js";
import { trimmed, withinCap, wellFormed } from "../text.js";

/** One activated electricity tariff flag record (aneel.R3). */
export interface TariffFlag {
  readonly id: number;
  readonly generatedDate: string;
  readonly competenceDate: string;
  readonly flagName: string;
  /** Raw value verbatim from `VlrAdicionalBandeira` (including `",00"` for Verde). */
  readonly additionalValue: string;
}

/** One page of tariff flags (aneel.R3). */
export interface TariffFlagPage {
  readonly items: readonly TariffFlag[];
  readonly hasMore: boolean;
}

/** Input record for {@link searchDatasets} (aneel.R4). */
export interface AneelDatasetSearchQuery {
  readonly query: string;
  readonly page?: number | null;
}

/** One public ANEEL dataset summary (aneel.R6). */
export interface AneelDatasetSummary {
  readonly id: string;
  readonly name: string;
  readonly title: string;
  readonly notes: string | null;
  readonly organization: string | null;
  readonly resourceCount: number;
  readonly modifiedAt: string | null;
  readonly licenseTitle: string | null;
}

/** One page of dataset summaries (aneel.R6). */
export interface AneelDatasetPage {
  readonly items: readonly AneelDatasetSummary[];
  readonly hasMore: boolean;
}

const BASE_URL = "https://dadosabertos.aneel.gov.br";
const RESOURCE_ID = "0591b8f6-fe54-437b-b72b-1aa2efd46e42";
const FLAG_PAGE_SIZE = 50;
const DATASET_PAGE_SIZE = 20;
const MAX_PAGE = 1_000_000;
const WHOLE = /^[0-9]+$/u;
const FLAGS_FN = "aneel.listTariffFlags";
const DATASETS_FN = "aneel.searchDatasets";
const QUERY_KEYS = new Set(["query", "page"]);

/** RFC 3986 percent-encoding of a query value (aneel.R5). */
function encodeValue(text: string): string {
  return encodeURIComponent(text).replace(
    /[!'()*]/gu,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

function pageOf(fn: string, value: unknown): number {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1 || value > MAX_PAGE) {
    throw badArgument(fn, "page", "aneel.R1", "page must be an integer from 1 to 1000000");
  }
  return value;
}

function queryTextOf(fn: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, "query", "aneel.R4", "query is over 256 code points");
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badInput(fn, "query", "aneel.R4", "query is not valid text");
  }
  const text = trimmed(value);
  if (text === "") {
    throw badArgument(fn, "query", "aneel.R4", "query is empty");
  }
  return text;
}

function parseQuery(fn: string, value: unknown): { text: string; page: number } {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw badArgument(fn, "query", "aneel.R4", "query must be an object");
  }
  const record = value as Record<string, unknown>;
  for (const key of Object.keys(record)) {
    if (!QUERY_KEYS.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  const text = queryTextOf(fn, record["query"]);
  const rawPage = record["page"];
  const page = rawPage === undefined || rawPage === null ? 1 : pageOf(fn, rawPage);
  return { text, page };
}

/** A whole number from 0 to 2^53 - 1, from its decimal text (144.0 is 144), else `upstream` (aneel.R3, aneel.R6). */
function wholeOf(fn: string, item: Item, name: string): number {
  const text = item.decimal(name);
  if (!WHOLE.test(text) || Number(text) > Number.MAX_SAFE_INTEGER) {
    throw mismatch(fn);
  }
  return Number(text);
}

function envelopeOf(fn: string, raw: string): Record<string, unknown> {
  const parsed = jsonOf(raw, true);
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
    throw mismatch(fn);
  }
  const env = parsed as Record<string, unknown>;
  if (env["success"] !== true) {
    throw mismatch(fn);
  }
  const result = env["result"];
  if (typeof result !== "object" || result === null || Array.isArray(result)) {
    throw mismatch(fn);
  }
  return result as Record<string, unknown>;
}

function isoDate(fn: string, item: Item, key: string): string {
  const text = item.text(key);
  if (parseDay(text) === undefined) {
    throw mismatch(fn);
  }
  return text;
}

function tariffFlagOf(fn: string, row: unknown): TariffFlag {
  const item = new Item(fn, row);
  return {
    id: wholeOf(fn, item, "_id"),
    generatedDate: isoDate(fn, item, "DatGeracaoConjuntoDados"),
    competenceDate: isoDate(fn, item, "DatCompetencia"),
    flagName: item.text("NomBandeiraAcionada"),
    additionalValue: item.text("VlrAdicionalBandeira"),
  };
}

function organizationOf(fn: string, record: Record<string, unknown>): string | null {
  if (!Object.hasOwn(record, "organization")) {
    throw mismatch(fn);
  }
  const org = record["organization"];
  if (org === null) {
    return null;
  }
  return new Item(fn, org).optText("title");
}

function datasetSummaryOf(fn: string, row: unknown): AneelDatasetSummary {
  const item = new Item(fn, row);
  const record = row as Record<string, unknown>;
  return {
    id: item.text("id"),
    name: item.text("name"),
    title: item.text("title"),
    notes: item.optText("notes"),
    organization: organizationOf(fn, record),
    resourceCount: wholeOf(fn, item, "num_resources"),
    modifiedAt: item.optText("metadata_modified"),
    licenseTitle: item.optText("license_title"),
  };
}

/**
 * Lists one page of ANEEL activated electricity tariff flags (50 records per page).
 */
export async function listTariffFlags(page = 1, options?: ClientOptions): Promise<TariffFlagPage> {
  const client = clientOf(FLAGS_FN, BASE_URL, options);
  const validPage = pageOf(FLAGS_FN, page);
  const offset = (validPage - 1) * FLAG_PAGE_SIZE;
  const path = `/api/3/action/datastore_search?resource_id=${RESOURCE_ID}&limit=${FLAG_PAGE_SIZE}&offset=${offset}`;
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", FLAGS_FN, `${FLAGS_FN}: HTTP 404`, {
      rule: "aneel.R7",
    });
  }
  const result = envelopeOf(FLAGS_FN, reply.text);
  const total = wholeOf(FLAGS_FN, new Item(FLAGS_FN, result), "total");
  const records = result["records"];
  if (!Array.isArray(records)) {
    throw mismatch(FLAGS_FN);
  }
  const items = records.map((row) => tariffFlagOf(FLAGS_FN, row));
  return { items, hasMore: offset + items.length < total };
}

/**
 * Searches public ANEEL datasets by text (20 results per page).
 */
export async function searchDatasets(
  query: AneelDatasetSearchQuery,
  options?: ClientOptions,
): Promise<AneelDatasetPage> {
  const client = clientOf(DATASETS_FN, BASE_URL, options);
  const { text, page } = parseQuery(DATASETS_FN, query);
  const start = (page - 1) * DATASET_PAGE_SIZE;
  const path = `/api/3/action/package_search?q=${encodeValue(text)}&rows=${DATASET_PAGE_SIZE}&start=${start}`;
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", DATASETS_FN, `${DATASETS_FN}: HTTP 404`, {
      rule: "aneel.R7",
    });
  }
  const result = envelopeOf(DATASETS_FN, reply.text);
  const count = wholeOf(DATASETS_FN, new Item(DATASETS_FN, result), "count");
  const results = result["results"];
  if (!Array.isArray(results)) {
    throw mismatch(DATASETS_FN);
  }
  const items = results.map((row) => datasetSummaryOf(DATASETS_FN, row));
  return { items, hasMore: start + items.length < count };
}
