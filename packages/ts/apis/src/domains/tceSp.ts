import { BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, getJson } from "../http.js";
import { type Item, by, listOf } from "../reply.js";
import { trimmed, withinCap } from "../text.js";

/** A municipality audited by TCE-SP, as published by `/api/json/municipios`. */
export interface TceSpMunicipality {
  /** URL slug used in revenue queries, e.g. `"aguas-de-teste"`. */
  readonly slug: string;
  /** Display name with accents, e.g. `"Águas de Teste"`. */
  readonly name: string;
}

/** Input record for `tceSp.listRevenues` (tceSp.R2, DEC-682). */
export interface RevenueQuery {
  /** TCE-SP municipality slug (trimmed, ASCII lowercased, `^[a-z0-9]+(-[a-z0-9]+)*$`). */
  readonly municipality: string;
  /** Fiscal year (`2014..2100`). */
  readonly year: number;
  /** Calendar month (`1..12`). */
  readonly month: number;
}

/**
 * One monthly municipal revenue row returned by TCE-SP.
 *
 * `amount` (`vl_arrecadacao`) stays verbatim in Brazilian format (e.g. `"3.792,38"`,
 * `"-2.214.853,95"`), without numeric conversion (tceSp.R4, DEC-681).
 */
export interface Revenue {
  /** Municipal agency (`orgao`). */
  readonly agency: string;
  /** Month label in Portuguese (`mes`), e.g. `"Janeiro"`. */
  readonly month: string;
  /** Resource source (`ds_fonte_recurso`). */
  readonly source: string;
  /** Fixed application code and description (`ds_cd_aplicacao_fixo`). */
  readonly application: string;
  /** Revenue heading (`ds_alinea`), preserved verbatim including HTML entities. */
  readonly heading: string;
  /** Revenue subheading (`ds_subalinea`), often `""`. */
  readonly subheading: string;
  /** Collected amount verbatim in Brazilian format (`vl_arrecadacao`), e.g. `"3.792,38"`. */
  readonly amount: string;
}

const BASE_URL = "https://transparencia.tce.sp.gov.br";
const SLUG_RE = /^[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*$/u;
const YEAR_MIN = 2014;
const YEAR_MAX = 2100;
const MONTH_MIN = 1;
const MONTH_MAX = 12;
const QUERY_KEYS = new Set(["municipality", "year", "month"]);

function badQuery(fn: string, field: string, message: string, rule = "tceSp.R2"): never {
  throw new BrasilInterfaceApiError("invalid_argument", fn, `${fn}: ${message}`, { rule, field });
}

function validateMunicipality(fn: string, raw: unknown): string {
  if (typeof raw !== "string") {
    badQuery(fn, "municipality", "municipality must be a string");
  }
  if (!withinCap(raw)) {
    badQuery(fn, "municipality", "municipality exceeds 256 code points");
  }
  const slug = trimmed(raw);
  if (!SLUG_RE.test(slug)) {
    badQuery(fn, "municipality", "municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$");
  }
  return slug.toLowerCase();
}

function validateIntRange(
  fn: string,
  raw: unknown,
  field: string,
  range: readonly [number, number],
): number {
  const [lo, hi] = range;
  if (typeof raw !== "number" || !Number.isInteger(raw)) {
    badQuery(fn, field, `${field} must be an integer`);
  }
  if (raw < lo || raw > hi) {
    badQuery(fn, field, `${field} must be between ${lo} and ${hi}`);
  }
  return raw;
}

function validateQuery(
  fn: string,
  query: unknown,
): { municipality: string; year: number; month: number } {
  if (typeof query !== "object" || query === null || Array.isArray(query)) {
    badQuery(fn, "query", "query must be an object");
  }
  const record = query as Record<string, unknown>;
  for (const key of Object.keys(record)) {
    if (!QUERY_KEYS.has(key)) {
      badQuery(fn, key, `unknown field ${key}`, "C-OPT-1");
    }
  }
  return {
    municipality: validateMunicipality(fn, record["municipality"]),
    year: validateIntRange(fn, record["year"], "year", [YEAR_MIN, YEAR_MAX]),
    month: validateIntRange(fn, record["month"], "month", [MONTH_MIN, MONTH_MAX]),
  };
}

function municipalityOf(raw: Item): TceSpMunicipality {
  return { slug: raw.text("municipio"), name: raw.text("municipio_extenso") };
}

function revenueOf(raw: Item): Revenue {
  return {
    agency: raw.text("orgao"),
    month: raw.text("mes"),
    source: raw.text("ds_fonte_recurso"),
    application: raw.text("ds_cd_aplicacao_fixo"),
    heading: raw.text("ds_alinea"),
    subheading: raw.text("ds_subalinea"),
    amount: raw.text("vl_arrecadacao"),
  };
}

/** Lists São Paulo municipalities audited by TCE-SP, sorted ascending by `slug`. */
export async function listMunicipalities(
  options?: ClientOptions,
): Promise<readonly TceSpMunicipality[]> {
  const fn = "tceSp.listMunicipalities";
  const body = await getJson(clientOf(fn, BASE_URL, options), "/api/json/municipios");
  return listOf(fn, body, municipalityOf).sort(by((m) => m.slug));
}

/**
 * Lists monthly revenues for a TCE-SP municipality in server order.
 *
 * `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion.
 */
export async function listRevenues(
  query: RevenueQuery,
  options?: ClientOptions,
): Promise<readonly Revenue[]> {
  const fn = "tceSp.listRevenues";
  const client = clientOf(fn, BASE_URL, options);
  const { municipality, year, month } = validateQuery(fn, query);
  const body = await getJson(client, `/api/json/receitas/${municipality}/${year}/${month}`);
  return listOf(fn, body, revenueOf);
}
