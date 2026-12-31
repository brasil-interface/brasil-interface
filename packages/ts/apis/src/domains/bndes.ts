import { badArgument, badInput, BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { mismatch } from "../reply.js";
import { trimmed, withinCap, wellFormed } from "../text.js";

/** Search parameters for BNDES CKAN datasets (bndes.R1). */
export interface BndesDatasetSearchQuery {
  readonly query: string;
  readonly page?: number | null;
}

/** One dataset summary returned by `searchDatasets` (bndes.R4). */
export interface BndesDatasetSummary {
  readonly id: string;
  readonly name: string;
  readonly title: string;
  readonly notes: string | null;
  readonly link: string | null;
  readonly organization: string | null;
  readonly modifiedAt: string | null;
  readonly resourceCount: number;
}

/** One page of dataset search results (bndes.R4). */
export interface BndesDatasetPage {
  readonly items: readonly BndesDatasetSummary[];
  readonly hasMore: boolean;
}

/** One downloadable or documented resource inside a dataset (bndes.R5). */
export interface BndesDatasetResource {
  readonly id: string;
  readonly name: string;
  readonly format: string;
  readonly resourceLink: string | null;
  readonly description: string | null;
  readonly size: number | null;
  readonly lastModified: string | null;
}

/** Full dataset metadata returned by `getDataset` (bndes.R5). */
export interface BndesDataset {
  readonly id: string;
  readonly name: string;
  readonly title: string;
  readonly notes: string | null;
  readonly link: string | null;
  readonly organization: string | null;
  readonly licenseTitle: string | null;
  readonly modifiedAt: string | null;
  readonly tags: readonly string[];
  readonly resources: readonly BndesDatasetResource[];
}

const BASE_URL = "https://dadosabertos.bndes.gov.br";
const PAGE_SIZE = 20;
const MAX_PAGE = Math.floor(Number.MAX_SAFE_INTEGER / PAGE_SIZE);
const QUERY_KEYS = new Set(["query", "page"]);

/** RFC 3986 percent-encoding of UTF-8 bytes (bndes.R3). */
function encodeValue(text: string): string {
  return encodeURIComponent(text).replace(
    /[!'()*]/gu,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

/** Validates a query or dataset name (bndes.R1, bndes.R2). */
function cleanText(
  spec: {
    fn: string;
    field: string;
    rule: string;
    notText: typeof badArgument | typeof badInput;
  },
  value: unknown,
): string {
  if (!withinCap(value)) {
    throw badArgument(spec.fn, spec.field, spec.rule, `${spec.field} is over 256 code points`);
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw spec.notText(spec.fn, spec.field, spec.rule, `${spec.field} is not valid text`);
  }
  const text = trimmed(value);
  if (text === "") {
    throw badArgument(spec.fn, spec.field, spec.rule, `${spec.field} is empty`);
  }
  return text;
}

/** Validates `BndesDatasetSearchQuery` and returns `(trimmedQuery, page)` (bndes.R1). */
function searchQueryOf(fn: string, raw: unknown): readonly [string, number] {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw badArgument(fn, "query", "bndes.R1", "query must be an object");
  }
  const obj = raw as Record<string, unknown>;
  for (const key of Object.keys(obj)) {
    if (!QUERY_KEYS.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  const text = cleanText(
    { fn, field: "query", rule: "bndes.R1", notText: badArgument },
    obj["query"],
  );
  const pageRaw = obj["page"];
  if (pageRaw === undefined || pageRaw === null) {
    return [text, 1];
  }
  if (
    typeof pageRaw !== "number" ||
    !Number.isSafeInteger(pageRaw) ||
    pageRaw < 1 ||
    pageRaw > MAX_PAGE
  ) {
    throw badArgument(fn, "page", "bndes.R1", `page must be an integer from 1 to ${MAX_PAGE}`);
  }
  return [text, pageRaw];
}

function recordOf(fn: string, value: unknown): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw mismatch(fn);
  }
  return value as Record<string, unknown>;
}

function envelopeOf(fn: string, text: string): Record<string, unknown> {
  const body = recordOf(fn, jsonOf(text));
  if (body["success"] !== true) {
    throw mismatch(fn);
  }
  return recordOf(fn, body["result"]);
}

function reqStr(fn: string, obj: Record<string, unknown>, key: string): string {
  const value = obj[key];
  if (typeof value !== "string") {
    throw mismatch(fn);
  }
  return value;
}

function optStr(
  fn: string,
  obj: Record<string, unknown>,
  key: string,
  blankNone = false,
): string | null {
  if (!Object.hasOwn(obj, key)) {
    throw mismatch(fn);
  }
  const value = obj[key];
  if (value === null) {
    return null;
  }
  if (typeof value !== "string") {
    throw mismatch(fn);
  }
  return blankNone && value === "" ? null : value;
}

function wholeOf(fn: string, value: unknown): number {
  if (
    typeof value !== "number" ||
    !Number.isSafeInteger(value) ||
    value < 0 ||
    Object.is(value, -0)
  ) {
    throw mismatch(fn);
  }
  return value;
}

function optWhole(fn: string, obj: Record<string, unknown>, key: string): number | null {
  if (!Object.hasOwn(obj, key)) {
    throw mismatch(fn);
  }
  const value = obj[key];
  return value === null ? null : wholeOf(fn, value);
}

function orgTitle(fn: string, obj: Record<string, unknown>): string | null {
  if (!Object.hasOwn(obj, keyOrg)) {
    throw mismatch(fn);
  }
  const org = obj[keyOrg];
  if (org === null) {
    return null;
  }
  return reqStr(fn, recordOf(fn, org), "title");
}

const keyOrg = "organization";

function summaryOf(fn: string, raw: unknown): BndesDatasetSummary {
  const item = recordOf(fn, raw);
  return {
    id: reqStr(fn, item, "id"),
    name: reqStr(fn, item, "name"),
    title: reqStr(fn, item, "title"),
    notes: optStr(fn, item, "notes"),
    link: optStr(fn, item, "url", true),
    organization: orgTitle(fn, item),
    modifiedAt: optStr(fn, item, "metadata_modified"),
    resourceCount: wholeOf(fn, item["num_resources"]),
  };
}

function resourceOf(fn: string, raw: unknown): BndesDatasetResource {
  const item = recordOf(fn, raw);
  return {
    id: reqStr(fn, item, "id"),
    name: reqStr(fn, item, "name"),
    format: reqStr(fn, item, "format"),
    resourceLink: optStr(fn, item, "url", true),
    description: optStr(fn, item, "description"),
    size: optWhole(fn, item, "size"),
    lastModified: optStr(fn, item, "last_modified"),
  };
}

/**
 * Search public datasets in the BNDES CKAN v3 catalog with fixed page size 20 (bndes.R1, R3, R4).
 */
export async function searchDatasets(
  query: BndesDatasetSearchQuery,
  options?: ClientOptions,
): Promise<BndesDatasetPage> {
  const fn = "bndes.searchDatasets";
  const client = clientOf(fn, BASE_URL, options);
  const [text, page] = searchQueryOf(fn, query);
  const start = (page - 1) * PAGE_SIZE;
  const path = `/api/3/action/package_search?q=${encodeValue(text)}&rows=${PAGE_SIZE}&start=${start}`;
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, {
      rule: "C-ERR-2",
    });
  }
  const result = envelopeOf(fn, reply.text);
  const count = wholeOf(fn, result["count"]);
  const rows = result["results"];
  if (!Array.isArray(rows)) {
    throw mismatch(fn);
  }
  const items = rows.map((row) => summaryOf(fn, row));
  return { items, hasMore: start + items.length < count };
}

/**
 * Fetch metadata and resources for a BNDES dataset by slug or UUID (bndes.R2, R3, R5).
 * Returns `null` on HTTP 404.
 */
export async function getDataset(
  name: string,
  options?: ClientOptions,
): Promise<BndesDataset | null> {
  const fn = "bndes.getDataset";
  const client = clientOf(fn, BASE_URL, options);
  const text = cleanText({ fn, field: "name", rule: "bndes.R2", notText: badInput }, name);
  const reply = await get(client, `/api/3/action/package_show?id=${encodeValue(text)}`);
  if (reply.status === 404) {
    return null;
  }
  const result = envelopeOf(fn, reply.text);
  const rawTags = result["tags"];
  const rawResources = result["resources"];
  if (!(Array.isArray(rawTags) && Array.isArray(rawResources))) {
    throw mismatch(fn);
  }
  const tags = rawTags.map((t) => reqStr(fn, recordOf(fn, t), "name"));
  const resources = rawResources.map((r) => resourceOf(fn, r));
  return {
    id: reqStr(fn, result, "id"),
    name: reqStr(fn, result, "name"),
    title: reqStr(fn, result, "title"),
    notes: optStr(fn, result, "notes"),
    link: optStr(fn, result, "url", true),
    organization: orgTitle(fn, result),
    licenseTitle: optStr(fn, result, "license_title"),
    modifiedAt: optStr(fn, result, "metadata_modified"),
    tags,
    resources,
  };
}
