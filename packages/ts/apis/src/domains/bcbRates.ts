import { badArgument, badInput, BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { parseDay } from "../isoDate.js";
import { Item, mismatch } from "../reply.js";
import { trimmed, withinCap, wellFormed } from "../text.js";

/** Query parameters for {@link listHomeLoanRates} (bcbRates.R1 to R3). */
export interface HomeLoanRatesQuery {
  /** Reference month in `YYYY-MM` format (month `01` to `12`). */
  readonly yearMonth: string;
  /** Optional exact credit modality filter. */
  readonly modality?: string | null;
  /** Optional 1-based page number (`1` to `10000000`, default `1`). */
  readonly page?: number | null;
}

/** One monthly home-loan rate row from Olinda `taxaJuros` v2 (`tipoModalidade = 'M'`, bcbRates.R5). */
export interface HomeLoanRate {
  readonly yearMonth: string;
  readonly monthLabel: string;
  readonly modality: string;
  readonly position: number;
  readonly institution: string;
  readonly cnpj8: string;
  readonly ratePerMonth: string;
  readonly ratePerYear: string;
}

/** One page of up to 100 monthly home-loan interest rates (bcbRates.R5). */
export interface HomeLoanRatePage {
  readonly items: readonly HomeLoanRate[];
  readonly hasMore: boolean;
}

/** Query parameters for {@link listDailyRates} (bcbRates.R2, R3, R9). */
export interface DailyRatesQuery {
  /** Period start date in ISO format `YYYY-MM-DD`. */
  readonly startDate: string;
  /** Optional exact segment filter (live values are uppercase: `PESSOA FÍSICA`, `PESSOA JURÍDICA`). */
  readonly segment?: string | null;
  /** Optional exact credit modality filter. */
  readonly modality?: string | null;
  /** Optional 1-based page number (`1` to `10000000`, default `1`). */
  readonly page?: number | null;
}

/** One daily interest rate row from Olinda `taxaJuros` v2 (`tipoModalidade = 'D'`, bcbRates.R10). */
export interface DailyRate {
  readonly startDate: string;
  readonly endDate: string;
  readonly segment: string;
  readonly modality: string;
  readonly position: number;
  readonly institution: string;
  readonly cnpj8: string;
  readonly ratePerMonth: string;
  readonly ratePerYear: string;
}

/** One page of up to 100 daily interest rates (bcbRates.R10). */
export interface DailyRatePage {
  readonly items: readonly DailyRate[];
  readonly hasMore: boolean;
}

/** One available daily period returned by {@link listDailyPeriods} (bcbRates.R11). */
export interface DailyPeriod {
  readonly startDate: string;
  readonly endDate: string;
}

const FN_HOME = "bcbRates.listHomeLoanRates";
const FN_DAILY = "bcbRates.listDailyRates";
const FN_PERIODS = "bcbRates.listDailyPeriods";
const BASE_URL = "https://olinda.bcb.gov.br";
const HOME_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes";
const DAILY_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo";
const PERIODS_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas";
const PAGE_SIZE = 100;
const MAX_PAGE = 10_000_000;
const YEAR_MONTH = /^[0-9]{4}-(0[1-9]|1[0-2])$/u;
const WHOLE = /^[0-9]+$/u;
const HOME_KEYS = new Set(["yearMonth", "modality", "page"]);
const DAILY_KEYS = new Set(["startDate", "segment", "modality", "page"]);

function odataLiteral(value: string): string {
  return encodeURIComponent(value.replaceAll("'", "''")).replace(
    /[!'()*]/gu,
    (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );
}

function checkText(fn: string, field: string, rule: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, field, rule, `${field} is over 256 code points`);
  }
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badInput(fn, field, rule, `${field} is not valid text`);
  }
  const text = trimmed(value);
  if (text === "") {
    throw badArgument(fn, field, rule, `${field} is empty`);
  }
  return text;
}

function optionalText(fn: string, field: string, rule: string, value: unknown): string | null {
  return value === undefined || value === null ? null : checkText(fn, field, rule, value);
}

function checkPage(fn: string, raw: unknown): number {
  if (raw === undefined || raw === null) {
    return 1;
  }
  if (typeof raw !== "number" || !Number.isInteger(raw) || raw < 1 || raw > MAX_PAGE) {
    throw badArgument(fn, "page", "bcbRates.R3", `page must be an integer from 1 to ${MAX_PAGE}`);
  }
  return raw;
}

function requireObject(fn: string, value: unknown, allowed: Set<string>): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw badArgument(fn, "query", "bcbRates.R1", "query must be an object");
  }
  const record = value as Record<string, unknown>;
  for (const key of Object.keys(record)) {
    if (!allowed.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  return record;
}

function wholeOf(fn: string, item: Item, name: string): number {
  const text = item.decimal(name);
  if (!WHOLE.test(text) || Number(text) > Number.MAX_SAFE_INTEGER) {
    throw mismatch(fn);
  }
  return Number(text);
}

async function fetchValues(
  client: ReturnType<typeof clientOf>,
  fn: string,
  path: string,
): Promise<unknown[]> {
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "bcbRates.R6" });
  }
  const { value } = new Object(jsonOf(reply.text, true)) as { value?: unknown };
  if (!Array.isArray(value)) {
    throw mismatch(fn);
  }
  return value;
}

function homeLoanRateOf(row: unknown): HomeLoanRate {
  const item = new Item(FN_HOME, row);
  return {
    yearMonth: item.text("anoMes"),
    monthLabel: item.text("Mes"),
    modality: item.text("Modalidade"),
    position: wholeOf(FN_HOME, item, "Posicao"),
    institution: item.text("InstituicaoFinanceira"),
    cnpj8: item.text("cnpj8"),
    ratePerMonth: item.decimal("TaxaJurosAoMes"),
    ratePerYear: item.decimal("TaxaJurosAoAno"),
  };
}

function dailyRateOf(row: unknown): DailyRate {
  const item = new Item(FN_DAILY, row);
  return {
    startDate: item.text("InicioPeriodo"),
    endDate: item.text("FimPeriodo"),
    segment: item.text("Segmento"),
    modality: item.text("Modalidade"),
    position: wholeOf(FN_DAILY, item, "Posicao"),
    institution: item.text("InstituicaoFinanceira"),
    cnpj8: item.text("cnpj8"),
    ratePerMonth: item.decimal("TaxaJurosAoMes"),
    ratePerYear: item.decimal("TaxaJurosAoAno"),
  };
}

/**
 * Lists one page (up to 100 rows) of historical average monthly home-loan interest rates
 * (`TaxasJurosMensalPorMes`, only the 6 `tipoModalidade = 'M'` modalities). Not a credit offer.
 */
export async function listHomeLoanRates(
  query: HomeLoanRatesQuery,
  options?: ClientOptions,
): Promise<HomeLoanRatePage> {
  const client = clientOf(FN_HOME, BASE_URL, options);
  const record = requireObject(FN_HOME, query, HOME_KEYS);
  const yearMonth = checkText(FN_HOME, "yearMonth", "bcbRates.R1", record["yearMonth"]);
  if (!YEAR_MONTH.test(yearMonth)) {
    throw badArgument(FN_HOME, "yearMonth", "bcbRates.R1", "yearMonth must match YYYY-MM");
  }
  const modality = optionalText(FN_HOME, "modality", "bcbRates.R2", record["modality"]);
  const page = checkPage(FN_HOME, record["page"]);
  let filter = `anoMes%20eq%20%27${odataLiteral(yearMonth)}%27`;
  if (modality !== null) {
    filter += `%20and%20Modalidade%20eq%20%27${odataLiteral(modality)}%27`;
  }
  const skip = (page - 1) * PAGE_SIZE;
  const rows = (
    await fetchValues(
      client,
      FN_HOME,
      `${HOME_PATH}?$filter=${filter}&$top=${PAGE_SIZE + 1}&$skip=${skip}&$format=json`,
    )
  ).map(homeLoanRateOf);
  return { items: rows.slice(0, PAGE_SIZE), hasMore: rows.length > PAGE_SIZE };
}

/**
 * Lists one page (up to 100 rows) of historical average daily interest rates
 * (`TaxasJurosDiariaPorInicioPeriodo`, `tipoModalidade = 'D'`). Not a credit offer.
 */
export async function listDailyRates(
  query: DailyRatesQuery,
  options?: ClientOptions,
): Promise<DailyRatePage> {
  const client = clientOf(FN_DAILY, BASE_URL, options);
  const record = requireObject(FN_DAILY, query, DAILY_KEYS);
  const startDate = checkText(FN_DAILY, "startDate", "bcbRates.R9", record["startDate"]);
  if (parseDay(startDate) === undefined) {
    throw badArgument(FN_DAILY, "startDate", "bcbRates.R9", "startDate must be a real YYYY-MM-DD");
  }
  const segment = optionalText(FN_DAILY, "segment", "bcbRates.R9", record["segment"]);
  const modality = optionalText(FN_DAILY, "modality", "bcbRates.R2", record["modality"]);
  const page = checkPage(FN_DAILY, record["page"]);
  let filter = `InicioPeriodo%20eq%20%27${odataLiteral(startDate)}%27`;
  if (segment !== null) {
    filter += `%20and%20Segmento%20eq%20%27${odataLiteral(segment)}%27`;
  }
  if (modality !== null) {
    filter += `%20and%20Modalidade%20eq%20%27${odataLiteral(modality)}%27`;
  }
  const skip = (page - 1) * PAGE_SIZE;
  const rows = (
    await fetchValues(
      client,
      FN_DAILY,
      `${DAILY_PATH}?$filter=${filter}&$top=${PAGE_SIZE + 1}&$skip=${skip}&$format=json`,
    )
  ).map(dailyRateOf);
  return { items: rows.slice(0, PAGE_SIZE), hasMore: rows.length > PAGE_SIZE };
}

/** Lists available daily periods (`ConsultaDatas`, `tipoModalidade = 'D'`, newest first). */
export async function listDailyPeriods(options?: ClientOptions): Promise<DailyPeriod[]> {
  const client = clientOf(FN_PERIODS, BASE_URL, options);
  const rows = await fetchValues(
    client,
    FN_PERIODS,
    `${PERIODS_PATH}?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json`,
  );
  return rows.map((row) => {
    const item = new Item(FN_PERIODS, row);
    return { startDate: item.text("inicioPeriodo"), endDate: item.text("fimPeriodo") };
  });
}
