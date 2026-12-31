import { BrasilInterfaceApiError, badArgument } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { Item, mismatch } from "../reply.js";
import { trimmed, wellFormed, withinCap } from "../text.js";

/** Filter and paging options for {@link listActionPlans} (transferegov.R1, DEC-666). */
export interface ActionPlanQuery {
  readonly year?: number | null;
  readonly beneficiaryCnpj?: string | null;
  readonly page?: number | null;
}

/** One special transfer action plan without bank, branch or account fields (transferegov.R3, DEC-665). */
export interface ActionPlan {
  readonly id: number;
  readonly code: string;
  readonly year: number;
  readonly modality: string;
  readonly status: string;
  readonly beneficiaryCnpj: string;
  readonly beneficiaryName: string;
  readonly beneficiaryUf: string;
  readonly parliamentarianName: string;
  readonly amendmentYear: string;
  readonly parliamentarianCode: string;
  readonly amendmentSequence: number;
  readonly amendmentNumber: string;
  readonly amendmentFormattedCode: string;
  readonly policyAreas: string | null;
  readonly budgetDescription: string | null;
  readonly impedimentReason: string | null;
  readonly currentExpenseAmount: string;
  readonly investmentAmount: string;
  readonly programId: number;
}

/** One page of action plans with lookahead `hasMore` (transferegov.R4, DEC-667). */
export interface ActionPlanPage {
  readonly items: readonly ActionPlan[];
  readonly hasMore: boolean;
}

const BASE_URL = "https://api.transferegov.gestao.gov.br";
const PATH = "/transferenciasespeciais/plano_acao_especial";
const PAGE_SIZE = 100;
const YEAR_MIN = 2020;
const YEAR_MAX = 9999;
const PAGE_MAX = 1_000_000;
const WHOLE = /^[0-9]+$/u;
const CNPJ = /^[0-9A-Za-z]{12}[0-9]{2}$/u;
const SEPARATORS = /[./\- ]/gu;
const QUERY_KEYS = new Set(["year", "beneficiaryCnpj", "page"]);
const SELECT = [
  "id_plano_acao",
  "codigo_plano_acao",
  "ano_plano_acao",
  "modalidade_plano_acao",
  "situacao_plano_acao",
  "cnpj_beneficiario_plano_acao",
  "nome_beneficiario_plano_acao",
  "uf_beneficiario_plano_acao",
  "nome_parlamentar_emenda_plano_acao",
  "ano_emenda_parlamentar_plano_acao",
  "codigo_parlamentar_emenda_plano_acao",
  "sequencial_emenda_parlamentar_plano_acao",
  "numero_emenda_parlamentar_plano_acao",
  "codigo_emenda_parlamentar_formatado_plano_acao",
  "codigo_descricao_areas_politicas_publicas_plano_acao",
  "descricao_programacao_orcamentaria_plano_acao",
  "motivo_impedimento_plano_acao",
  "valor_custeio_plano_acao",
  "valor_investimento_plano_acao",
  "id_programa",
].join(",");

function intField(
  fn: string,
  field: string,
  value: unknown,
  bounds: readonly [number, number],
): number {
  const [min, max] = bounds;
  if (typeof value !== "number" || !Number.isFinite(value) || !Number.isInteger(value)) {
    throw badArgument(fn, field, "transferegov.R1", `${field} must be an integer`);
  }
  if (value < min || value > max) {
    throw badArgument(fn, field, "transferegov.R1", `${field} must be between ${min} and ${max}`);
  }
  return value;
}

function cnpjField(fn: string, value: unknown): string {
  if (typeof value !== "string" || !wellFormed(value)) {
    throw badArgument(
      fn,
      "beneficiaryCnpj",
      "transferegov.R1",
      "beneficiaryCnpj is not valid text",
    );
  }
  if (!withinCap(value)) {
    throw badArgument(
      fn,
      "beneficiaryCnpj",
      "transferegov.R1",
      "beneficiaryCnpj is over 256 code points",
    );
  }
  const cleaned = trimmed(value).replace(SEPARATORS, "");
  if (!CNPJ.test(cleaned)) {
    throw badArgument(
      fn,
      "beneficiaryCnpj",
      "transferegov.R1",
      "beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits",
    );
  }
  return cleaned.toUpperCase();
}

function queryOf(
  fn: string,
  raw: unknown,
): { year: number | null; beneficiaryCnpj: string | null; page: number } {
  if (typeof raw !== "object" || raw === null || Array.isArray(raw)) {
    throw badArgument(fn, "query", "transferegov.R1", "query must be an object");
  }
  const record = raw as Record<string, unknown>;
  for (const key of Object.keys(record)) {
    if (!QUERY_KEYS.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field ${key}`);
    }
  }
  const { year: yearRaw, beneficiaryCnpj: cnpjRaw, page: pageRaw } = raw as ActionPlanQuery;
  const year =
    yearRaw === undefined || yearRaw === null
      ? null
      : intField(fn, "year", yearRaw, [YEAR_MIN, YEAR_MAX]);
  const beneficiaryCnpj = cnpjRaw === undefined || cnpjRaw === null ? null : cnpjField(fn, cnpjRaw);
  const page =
    pageRaw === undefined || pageRaw === null ? 1 : intField(fn, "page", pageRaw, [1, PAGE_MAX]);
  return { year, beneficiaryCnpj, page };
}

function wholeOf(fn: string, item: Item, name: string): number {
  const text = item.decimal(name);
  if (!WHOLE.test(text) || Number(text) > Number.MAX_SAFE_INTEGER) {
    throw mismatch(fn);
  }
  return Number(text);
}

function actionPlanOf(fn: string, row: unknown): ActionPlan {
  const item = new Item(fn, row);
  return {
    id: wholeOf(fn, item, "id_plano_acao"),
    code: item.text("codigo_plano_acao"),
    year: wholeOf(fn, item, "ano_plano_acao"),
    modality: item.text("modalidade_plano_acao"),
    status: item.text("situacao_plano_acao"),
    beneficiaryCnpj: item.text("cnpj_beneficiario_plano_acao"),
    beneficiaryName: item.text("nome_beneficiario_plano_acao"),
    beneficiaryUf: item.text("uf_beneficiario_plano_acao"),
    parliamentarianName: item.text("nome_parlamentar_emenda_plano_acao"),
    amendmentYear: item.text("ano_emenda_parlamentar_plano_acao"),
    parliamentarianCode: item.text("codigo_parlamentar_emenda_plano_acao"),
    amendmentSequence: wholeOf(fn, item, "sequencial_emenda_parlamentar_plano_acao"),
    amendmentNumber: item.text("numero_emenda_parlamentar_plano_acao"),
    amendmentFormattedCode: item.text("codigo_emenda_parlamentar_formatado_plano_acao"),
    policyAreas: item.optText("codigo_descricao_areas_politicas_publicas_plano_acao"),
    budgetDescription: item.optText("descricao_programacao_orcamentaria_plano_acao"),
    impedimentReason: item.optText("motivo_impedimento_plano_acao"),
    currentExpenseAmount: item.decimal("valor_custeio_plano_acao"),
    investmentAmount: item.decimal("valor_investimento_plano_acao"),
    programId: wholeOf(fn, item, "id_programa"),
  };
}

/**
 * Lists special transfer action plans (*Emendas PIX*) from the TransfereGov PostgREST API,
 * excluding all bank, branch and account fields (DEC-665). Uses fixed `id_plano_acao.asc` order
 * and lookahead `limit=101` paging to report `hasMore` accurately (DEC-667).
 */
export async function listActionPlans(
  query: ActionPlanQuery,
  options?: ClientOptions,
): Promise<ActionPlanPage> {
  const fn = "transferegov.listActionPlans";
  const client = clientOf(fn, BASE_URL, options);
  const { year, beneficiaryCnpj, page } = queryOf(fn, query);
  const params = [`select=${SELECT}`];
  if (year !== null) {
    params.push(`ano_plano_acao=eq.${year}`);
  }
  if (beneficiaryCnpj !== null) {
    params.push(`cnpj_beneficiario_plano_acao=eq.${beneficiaryCnpj}`);
  }
  params.push("order=id_plano_acao.asc");
  params.push(`limit=${PAGE_SIZE + 1}`);
  params.push(`offset=${(page - 1) * PAGE_SIZE}`);
  const reply = await get(client, `${PATH}?${params.join("&")}`);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, {
      rule: "transferegov.R6",
    });
  }
  const body = jsonOf(reply.text, true);
  if (!Array.isArray(body)) {
    throw mismatch(fn);
  }
  const rows = body.map((row) => actionPlanOf(fn, row));
  const hasMore = rows.length > PAGE_SIZE;
  return { items: hasMore ? rows.slice(0, PAGE_SIZE) : rows, hasMore };
}
