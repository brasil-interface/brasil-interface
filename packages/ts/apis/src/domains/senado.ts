import { badArgument, BrasilInterfaceApiError } from "../errors.js";
import { type ClientOptions, clientOf, get, jsonOf } from "../http.js";
import { parseDay } from "../isoDate.js";
import { arrayOf, mismatch, textOf } from "../reply.js";

/** A senator's public identification details (senado.R5, senado.R6, DEC-512). */
export interface Senator {
  readonly code: string;
  readonly name: string;
  readonly fullName: string;
  readonly gender: string;
  readonly party: string | null;
  readonly uf: string;
  readonly photo: string | null;
  readonly page: string | null;
  readonly email: string | null;
}

/** A legislative matter returned by `/dadosabertos/processo` (senado.R7). */
export interface Matter {
  readonly id: number;
  readonly code: number;
  readonly identification: string;
  readonly inProgress: boolean;
  readonly documentType: string | null;
  readonly summary: string | null;
  readonly author: string | null;
  /** ISO date `YYYY-MM-DD`, or `null`. */
  readonly presentedOn: string | null;
  readonly currentStatus: string | null;
  readonly document: string | null;
}

const BASE_URL = "https://legis.senado.leg.br";
const MAX_CODE = Number.MAX_SAFE_INTEGER;

function codeOf(fn: string, value: unknown): number {
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1 || value > MAX_CODE) {
    throw badArgument(fn, "code", "senado.R1", "code must be an integer from 1 to 2^53 - 1");
  }
  return value;
}

function recordOf(fn: string, value: unknown): Record<string, unknown> {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw mismatch(fn);
  }
  return value as Record<string, unknown>;
}

function optText(fn: string, obj: Record<string, unknown>, key: string): string | null {
  const value = obj[key];
  if (value === undefined || value === null) {
    return null;
  }
  return textOf(fn, value);
}

function optDate(fn: string, obj: Record<string, unknown>, key: string): string | null {
  const text = optText(fn, obj, key);
  if (text === null) {
    return null;
  }
  if (parseDay(text) === undefined) {
    throw mismatch(fn);
  }
  return text;
}

function senatorOf(fn: string, holder: unknown): Senator {
  const ip = recordOf(fn, recordOf(fn, holder)["IdentificacaoParlamentar"]);
  return {
    code: textOf(fn, ip["CodigoParlamentar"]),
    name: textOf(fn, ip["NomeParlamentar"]),
    fullName: textOf(fn, ip["NomeCompletoParlamentar"]),
    gender: textOf(fn, ip["SexoParlamentar"]),
    party: optText(fn, ip, "SiglaPartidoParlamentar"),
    uf: textOf(fn, ip["UfParlamentar"]),
    photo: optText(fn, ip, "UrlFotoParlamentar"),
    page: optText(fn, ip, "UrlPaginaParlamentar"),
    email: optText(fn, ip, "EmailParlamentar"),
  };
}

function reqInt(fn: string, obj: Record<string, unknown>, key: string): number {
  const value = obj[key];
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1 || value > MAX_CODE) {
    throw mismatch(fn);
  }
  return value;
}

function matterOf(fn: string, raw: unknown): Matter {
  const m = recordOf(fn, raw);
  const tram = textOf(fn, m["tramitando"]);
  let inProgress: boolean;
  if (tram === "Sim") {
    inProgress = true;
  } else if (tram === "Não") {
    inProgress = false;
  } else {
    throw mismatch(fn);
  }
  return {
    id: reqInt(fn, m, "id"),
    code: reqInt(fn, m, "codigoMateria"),
    identification: textOf(fn, m["identificacao"]),
    inProgress,
    documentType: optText(fn, m, "tipoDocumento"),
    summary: optText(fn, m, "ementa"),
    author: optText(fn, m, "autoria"),
    presentedOn: optDate(fn, m, "dataApresentacao"),
    currentStatus: optText(fn, m, "situacaoAtual"),
    document: optText(fn, m, "urlDocumento"),
  };
}

async function fetchJson(
  fn: string,
  path: string,
  client: ReturnType<typeof clientOf>,
): Promise<unknown> {
  const reply = await get(client, path);
  if (reply.status === 404) {
    throw new BrasilInterfaceApiError("not_found", fn, `${fn}: HTTP 404`, { rule: "senado.R8" });
  }
  return jsonOf(reply.text);
}

/**
 * List senators currently in office from the Senado Federal Open Data API (senado.R2, senado.R5).
 * Order is preserved as returned by the service.
 */
export async function listSenators(options?: ClientOptions): Promise<readonly Senator[]> {
  const fn = "senado.listSenators";
  const client = clientOf(fn, BASE_URL, options);
  const body = recordOf(fn, await fetchJson(fn, "/dadosabertos/senador/lista/atual.json", client));
  const root = recordOf(fn, body["ListaParlamentarEmExercicio"]);
  const ps = recordOf(fn, root["Parlamentares"]);
  return arrayOf(fn, ps["Parlamentar"]).map((item) => senatorOf(fn, item));
}

/**
 * Look up a senator's public identification details by numeric code (senado.R1, senado.R3, senado.R6).
 * Returns `null` when the API answers HTTP 200 without `Parlamentar` (DEC-511).
 */
export async function getSenator(code: number, options?: ClientOptions): Promise<Senator | null> {
  const fn = "senado.getSenator";
  const client = clientOf(fn, BASE_URL, options);
  const id = codeOf(fn, code);
  const body = recordOf(fn, await fetchJson(fn, `/dadosabertos/senador/${id}.json`, client));
  const det = recordOf(fn, body["DetalheParlamentar"]);
  const parl = det["Parlamentar"];
  if (parl === undefined || parl === null) {
    return null;
  }
  return senatorOf(fn, parl);
}

/**
 * Look up a legislative matter by numeric code (senado.R1, senado.R4, senado.R7).
 * Returns `null` when `/dadosabertos/processo?codigoMateria={code}` answers HTTP 200 with `[]`
 * (DEC-511). Raises `upstream` when more than one row is returned.
 */
export async function getMatter(code: number, options?: ClientOptions): Promise<Matter | null> {
  const fn = "senado.getMatter";
  const client = clientOf(fn, BASE_URL, options);
  const id = codeOf(fn, code);
  const rows = arrayOf(
    fn,
    await fetchJson(fn, `/dadosabertos/processo?codigoMateria=${id}`, client),
  );
  if (rows.length === 0) {
    return null;
  }
  if (rows.length > 1) {
    throw mismatch(fn);
  }
  return matterOf(fn, rows[0]);
}
