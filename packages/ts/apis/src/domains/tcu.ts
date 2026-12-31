import { BrasilInterfaceApiError, badArgument, badInput } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf, post } from "../http.js";
import { parseDay } from "../isoDate.js";
import { Item, mismatch } from "../reply.js";

/** One public TCU ruling (`acórdão`, tcu.R3). */
export interface Ruling {
  readonly key: string;
  readonly type: string;
  readonly year: string;
  readonly title: string;
  readonly number: string;
  readonly minutesNumber: string | null;
  readonly panel: string;
  /** ISO date of the session, `YYYY-MM-DD`. */
  readonly sessionDate: string;
  readonly rapporteur: string;
  readonly status: string;
  readonly summary: string | null;
  readonly file: string | null;
  readonly pdf: string | null;
  readonly link: string | null;
}

/** One debarred legal entity (CNPJ) sanctioned by TCU (tcu.R7). */
export interface DebarredCompany {
  readonly caseNumber: string;
  readonly name: string;
  readonly cnpj: string | null;
  readonly municipality: string | null;
  readonly state: string | null;
  readonly rulingNumber: string;
  /** ISO date, `YYYY-MM-DD`. */
  readonly rulingDate: string;
  /** ISO date, `YYYY-MM-DD`. */
  readonly finalJudgmentDate: string;
  /** ISO date, `YYYY-MM-DD`. */
  readonly sanctionEndDate: string;
  readonly deliberations: string;
  readonly tracking: string;
}

const RULINGS_BASE = "https://dados-abertos.apps.tcu.gov.br";
const RULINGS_PATH = "/api/acordao/recupera-acordaos";
const DEBARRED_BASE = "https://certidoes.apps.tcu.gov.br";
const DEBARRED_PATH = "/api/publico/responsaveis-inidoneos";
const BR_DATE = /^(?<day>[0-9]{2})\/(?<month>[0-9]{2})\/(?<year>[0-9]{4})$/u;

function brDateOf(fn: string, item: Item, field: string): string {
  const raw = item.text(field);
  const groups = BR_DATE.exec(raw)?.groups;
  if (groups === undefined) {
    throw mismatch(fn);
  }
  const iso = `${groups["year"]}-${groups["month"]}-${groups["day"]}`;
  if (parseDay(iso) === undefined) {
    throw mismatch(fn);
  }
  return iso;
}

function intInRange(
  spec: { readonly fn: string; readonly field: string; readonly rule: string },
  value: unknown,
  bounds: readonly [number, number],
): number {
  const [min, max] = bounds;
  if (typeof value !== "number" || !Number.isFinite(value) || !Number.isInteger(value)) {
    throw badInput(spec.fn, spec.field, spec.rule, `${spec.field} must be an integer`);
  }
  if (value < min || value > max) {
    throw badArgument(
      spec.fn,
      spec.field,
      spec.rule,
      `${spec.field} must be between ${min} and ${max}`,
    );
  }
  return value;
}

function rulingOf(fn: string, row: unknown): Ruling {
  const item = new Item(fn, row);
  return {
    key: item.text("key"),
    type: item.text("tipo"),
    year: item.text("anoAcordao"),
    title: item.text("titulo"),
    number: item.text("numeroAcordao"),
    minutesNumber: item.optText("numeroAta"),
    panel: item.text("colegiado"),
    sessionDate: brDateOf(fn, item, "dataSessao"),
    rapporteur: item.text("relator"),
    status: item.text("situacao"),
    summary: item.optText("sumario"),
    file: item.optText("urlArquivo"),
    pdf: item.optText("urlArquivoPdf"),
    link: item.optText("urlAcordao"),
  };
}

function debarredOf(fn: string, row: unknown): DebarredCompany | null {
  const item = new Item(fn, row);
  if (item.text("tipoRegistro") !== "CNPJ") {
    return null;
  }
  return {
    caseNumber: item.text("numeroProcessoFormatado"),
    name: item.text("nome"),
    cnpj: item.optText("numeroRegistro"),
    municipality: item.optText("municipio"),
    state: item.optText("uf"),
    rulingNumber: item.text("numeroAcordaoFormatado"),
    rulingDate: brDateOf(fn, item, "dataAcordao"),
    finalJudgmentDate: brDateOf(fn, item, "dataTransitoEmJulgado"),
    sanctionEndDate: brDateOf(fn, item, "dataFinalSancao"),
    deliberations: item.text("linkDeliberacoesProcesso"),
    tracking: item.text("linkAcompanhamentoProcesso"),
  };
}

/**
 * List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9).
 * Throws {@link BrasilInterfaceApiError} for bad options/parameters or network/upstream failures.
 */
export async function listRulings(
  offset: number,
  limit: number,
  options?: ClientOptions,
): Promise<readonly Ruling[]> {
  const fn = "tcu.listRulings";
  const client = clientOf(fn, RULINGS_BASE, options);
  const start = intInRange({ fn, field: "offset", rule: "tcu.R1" }, offset, [
    0,
    Number.MAX_SAFE_INTEGER,
  ]);
  const count = intInRange({ fn, field: "limit", rule: "tcu.R2" }, limit, [1, 100]);
  const reply = await get(client, `${RULINGS_PATH}?inicio=${start}&quantidade=${count}`);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "tcu.R5" });
  }
  const body = jsonOf(reply.text);
  if (!Array.isArray(body)) {
    throw mismatch(fn);
  }
  return body.map((row) => rulingOf(fn, row));
}

/**
 * List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8).
 * Non-CNPJ rows are skipped so private-citizen data is never returned.
 */
export async function listDebarredCompanies(
  options?: ClientOptions,
): Promise<readonly DebarredCompany[]> {
  const fn = "tcu.listDebarredCompanies";
  const client = clientOf(fn, DEBARRED_BASE, options);
  const reply = await post(client, DEBARRED_PATH, "{}");
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "tcu.R8" });
  }
  const body = jsonOf(reply.text);
  if (!Array.isArray(body)) {
    throw mismatch(fn);
  }
  const companies: DebarredCompany[] = [];
  for (const row of body) {
    const company = debarredOf(fn, row);
    if (company !== null) {
      companies.push(company);
    }
  }
  return companies;
}
