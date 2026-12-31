import { badArgument, badInput, BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { arrayOf, Item, mismatch } from "../reply.js";
import { textOf, trimmed, ufOf, withinCap } from "../text.js";

/** One federal deputy row from `GET /api/v2/deputados` (camara.R5). */
export interface DeputySummary {
  readonly id: number;
  readonly name: string;
  readonly party: string;
  readonly uf: string;
  readonly legislature: number;
  readonly photo: string | null;
  readonly email: string | null;
}

/** Public details of one federal deputy from `GET /api/v2/deputados/{deputyId}` (camara.R6, DEC-501). */
export interface Deputy {
  readonly id: number;
  readonly name: string;
  readonly civilName: string;
  readonly party: string;
  readonly uf: string;
  readonly legislature: number;
  readonly status: string | null;
  readonly email: string | null;
  readonly photo: string | null;
  readonly education: string | null;
  readonly birthUf: string | null;
  readonly birthCity: string | null;
  readonly website: string | null;
}

/** One legislative bill row from `GET /api/v2/proposicoes` (camara.R7). */
export interface BillSummary {
  readonly id: number;
  readonly billType: string;
  readonly typeCode: number;
  readonly number: number;
  readonly year: number;
  readonly summary: string;
  readonly presentedAt: string | null;
}

/** One page of legislative bills from `GET /api/v2/proposicoes` (camara.R7). */
export interface BillPage {
  readonly items: readonly BillSummary[];
  readonly hasMore: boolean;
}

/** Public details of one legislative bill from `GET /api/v2/proposicoes/{billId}` (camara.R7). */
export interface Bill {
  readonly id: number;
  readonly billType: string;
  readonly typeCode: number;
  readonly number: number;
  readonly year: number;
  readonly summary: string;
  readonly presentedAt: string | null;
  readonly typeDescription: string | null;
  readonly detailedSummary: string | null;
  readonly keywords: string | null;
  readonly status: string | null;
  readonly statusBody: string | null;
  readonly fullText: string | null;
}

const BASE_URL = "https://dadosabertos.camara.leg.br";
const BILL_TYPE = /^[A-Za-z]{1,10}$/u;
const MIN_YEAR = 1900;
const MAX_YEAR = 2199;

interface IntBound {
  readonly fn: string;
  readonly field: string;
  readonly lo: number;
  readonly hi: number;
  readonly rule: string;
}

function intArg(value: unknown, bound: IntBound): number {
  if (
    typeof value !== "number" ||
    !Number.isSafeInteger(value) ||
    value < bound.lo ||
    value > bound.hi
  ) {
    throw badArgument(
      bound.fn,
      bound.field,
      bound.rule,
      `${bound.field} must be an integer from ${bound.lo} to ${bound.hi}`,
    );
  }
  return value;
}

function billTypeOf(fn: string, value: unknown): string {
  if (!withinCap(value)) {
    throw badArgument(fn, "billType", "camara.R3", "billType is over 256 code points");
  }
  const raw = trimmed(textOf(fn, "billType", "camara.R3", value));
  if (!BILL_TYPE.test(raw)) {
    throw badArgument(fn, "billType", "camara.R3", "billType must be 1 to 10 ASCII letters");
  }
  return raw.toUpperCase();
}

function reqObj(fn: string, record: Record<string, unknown>, key: string): Record<string, unknown> {
  if (!(key in record)) {
    throw mismatch(fn);
  }
  const value = record[key];
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw mismatch(fn);
  }
  return value as Record<string, unknown>;
}

function optObj(
  fn: string,
  record: Record<string, unknown>,
  key: string,
): Record<string, unknown> | null {
  if (!(key in record)) {
    throw mismatch(fn);
  }
  const value = record[key];
  if (value === null) {
    return null;
  }
  if (typeof value !== "object" || Array.isArray(value)) {
    throw mismatch(fn);
  }
  return value as Record<string, unknown>;
}

function reqInt(fn: string, record: Record<string, unknown>, key: string, lo: number): number {
  if (!(key in record)) {
    throw mismatch(fn);
  }
  const value = record[key];
  if (
    typeof value !== "number" ||
    !Number.isSafeInteger(value) ||
    value < lo ||
    Object.is(value, -0)
  ) {
    throw mismatch(fn);
  }
  return value;
}

function pageArg(fn: string, value: unknown): number {
  if (typeof value !== "number" || !Number.isInteger(value)) {
    throw badInput(fn, "page", "camara.R3", "page must be an integer");
  }
  return intArg(value, {
    fn,
    field: "page",
    lo: 1,
    hi: Number.MAX_SAFE_INTEGER,
    rule: "camara.R3",
  });
}

function hasNextLink(fn: string, parsed: Record<string, unknown>): boolean {
  if (!("links" in parsed)) {
    throw mismatch(fn);
  }
  let hasNext = false;
  for (const entry of arrayOf(fn, parsed["links"])) {
    if (new Item(fn, entry).text("rel") === "next") {
      hasNext = true;
    }
  }
  return hasNext;
}

function envelopeOf(fn: string, text: string): Record<string, unknown> {
  const parsed = jsonOf(text);
  if (
    typeof parsed !== "object" ||
    parsed === null ||
    Array.isArray(parsed) ||
    !("dados" in parsed)
  ) {
    throw mismatch(fn);
  }
  return parsed as Record<string, unknown>;
}

function dadosOf(fn: string, text: string): unknown {
  return envelopeOf(fn, text)["dados"];
}

function deputySummaryOf(fn: string, raw: unknown): DeputySummary {
  const item = new Item(fn, raw);
  const record = raw as Record<string, unknown>;
  return {
    id: reqInt(fn, record, "id", 1),
    name: item.text("nome"),
    party: item.text("siglaPartido"),
    uf: item.text("siglaUf"),
    legislature: reqInt(fn, record, "idLegislatura", 0),
    photo: item.optText("urlFoto"),
    email: item.optText("email"),
  };
}

function deputyOf(fn: string, raw: unknown): Deputy {
  const item = new Item(fn, raw);
  const record = raw as Record<string, unknown>;
  const statusRec = reqObj(fn, record, "ultimoStatus");
  const status = new Item(fn, statusRec);
  let email = status.optText("email");
  const cabinet = optObj(fn, statusRec, "gabinete");
  if (email === null && cabinet !== null) {
    email = new Item(fn, cabinet).optText("email");
  }
  return {
    id: reqInt(fn, record, "id", 1),
    name: status.text("nome"),
    civilName: item.text("nomeCivil"),
    party: status.text("siglaPartido"),
    uf: status.text("siglaUf"),
    legislature: reqInt(fn, statusRec, "idLegislatura", 0),
    status: status.optText("situacao"),
    email,
    photo: status.optText("urlFoto"),
    education: item.optText("escolaridade"),
    birthUf: item.optText("ufNascimento"),
    birthCity: item.optText("municipioNascimento"),
    website: item.optText("urlWebsite"),
  };
}

function billSummaryOf(fn: string, raw: unknown): BillSummary {
  const item = new Item(fn, raw);
  const record = raw as Record<string, unknown>;
  return {
    id: reqInt(fn, record, "id", 1),
    billType: item.text("siglaTipo"),
    typeCode: reqInt(fn, record, "codTipo", 0),
    number: reqInt(fn, record, "numero", 0),
    year: reqInt(fn, record, "ano", 0),
    summary: item.text("ementa"),
    presentedAt: item.optText("dataApresentacao"),
  };
}

function billOf(fn: string, raw: unknown): Bill {
  const base = billSummaryOf(fn, raw);
  const item = new Item(fn, raw);
  const record = raw as Record<string, unknown>;
  const procRec = optObj(fn, record, "statusProposicao");
  const proc = procRec === null ? null : new Item(fn, procRec);
  return {
    ...base,
    typeDescription: item.optText("descricaoTipo"),
    detailedSummary: item.optText("ementaDetalhada"),
    keywords: item.optText("keywords"),
    status: proc === null ? null : proc.optText("descricaoSituacao"),
    statusBody: proc === null ? null : proc.optText("siglaOrgao"),
    fullText: item.optText("urlInteiroTeor"),
  };
}

/** List federal deputies of one UF (up to 100 per call, camara.R1, R4, R5). */
export async function listDeputies(
  uf: string,
  options?: ClientOptions,
): Promise<readonly DeputySummary[]> {
  const fn = "camara.listDeputies";
  const client = clientOf(fn, BASE_URL, options);
  const code = ufOf(fn, uf);
  const reply = await get(
    client,
    `/api/v2/deputados?siglaUf=${code}&itens=100&ordem=ASC&ordenarPor=nome`,
  );
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "camara.R8" });
  }
  return arrayOf(fn, dadosOf(fn, reply.text)).map((row) => deputySummaryOf(fn, row));
}

/** Public details of one deputy by id, or null on HTTP 404 (camara.R2, R4, R6, R8). */
export async function getDeputy(deputyId: number, options?: ClientOptions): Promise<Deputy | null> {
  const fn = "camara.getDeputy";
  const client = clientOf(fn, BASE_URL, options);
  const validId = intArg(deputyId, {
    fn,
    field: "deputyId",
    lo: 1,
    hi: Number.MAX_SAFE_INTEGER,
    rule: "camara.R2",
  });
  const reply = await get(client, `/api/v2/deputados/${validId}`);
  if (reply.status === 404) {
    return null;
  }
  return deputyOf(fn, dadosOf(fn, reply.text));
}

/** List one page of legislative bills by type code, year and page (up to 100 per call, camara.R3, R4, R7). */
export async function listBills(
  billType: string,
  year: number,
  page = 1,
  options?: ClientOptions,
): Promise<BillPage> {
  const fn = "camara.listBills";
  const client = clientOf(fn, BASE_URL, options);
  const kind = billTypeOf(fn, billType);
  const validYear = intArg(year, {
    fn,
    field: "year",
    lo: MIN_YEAR,
    hi: MAX_YEAR,
    rule: "camara.R3",
  });
  const validPage = pageArg(fn, page);
  const reply = await get(
    client,
    `/api/v2/proposicoes?siglaTipo=${kind}&ano=${validYear}&pagina=${validPage}&itens=100&ordem=ASC&ordenarPor=id`,
  );
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "camara.R8" });
  }
  const envelope = envelopeOf(fn, reply.text);
  return {
    items: arrayOf(fn, envelope["dados"]).map((row) => billSummaryOf(fn, row)),
    hasMore: hasNextLink(fn, envelope),
  };
}

/** Public details of one legislative bill by id, or null on HTTP 404 (camara.R2, R4, R7, R8). */
export async function getBill(billId: number, options?: ClientOptions): Promise<Bill | null> {
  const fn = "camara.getBill";
  const client = clientOf(fn, BASE_URL, options);
  const validId = intArg(billId, {
    fn,
    field: "billId",
    lo: 1,
    hi: Number.MAX_SAFE_INTEGER,
    rule: "camara.R2",
  });
  const reply = await get(client, `/api/v2/proposicoes/${validId}`);
  if (reply.status === 404) {
    return null;
  }
  return billOf(fn, dadosOf(fn, reply.text));
}
