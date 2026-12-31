/**
 * The invoices (NF-e) and events the tax authority keeps for a company, from `NFeDistribuicaoDFe`. It needs the
 * company's own ICP-Brasil certificate. Rules and sources: `spec/domains/receivedInvoice/rules.en.md`.
 */

import { cnpjOf, cpfOf, nfeKeyOf } from "../documentNumbers.js";
import { BrasilInterfaceApiError, badArgument, badInput } from "../errors.js";
import { type Client, clientOf, MEBIBYTE, optionsOf, request } from "../http.js";
import { childrenOf, type Element, elementAt, isNamed, rootOf } from "../xml.js";
import { documentOf, NFE, textAt } from "./receivedInvoiceDocument.js";
import { tlsOf, withTls } from "./receivedInvoicePlatform.js";
import type {
  GetByKeyRequest,
  GetByNsuRequest,
  ListSinceRequest,
  ReceivedDocument,
  ReceivedInvoiceOptions,
  ReceivedInvoicePage,
  ReceivedInvoiceRequest,
} from "./receivedInvoiceTypes.js";

export type * from "./receivedInvoiceTypes.js";

const ENVIRONMENTS = new Map([
  ["production", { root: "https://www1.nfe.fazenda.gov.br", code: "1" }],
  ["test", { root: "https://hom1.nfe.fazenda.gov.br", code: "2" }],
]);
const PATH = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx";
const FAKE_SERVER = /^https:\/\/127\.0\.0\.1:[1-9][0-9]{0,4}\/$/u;
const SOAP = "http://schemas.xmlsoap.org/soap/envelope/";
const WSDL = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe";
const STATE = /^(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])$/u;
const ZEROS = /^0+$/u;
const NSU = /^[0-9]{1,15}$/u;
const MODEL = "55";
const PAGE_SIZE = 50;
const OWN_OPTIONS = ["serverCaPem"];
/** The most bytes of a reply (receivedInvoice.R4). */
const MAX_REPLY = 16 * MEBIBYTE;
/** What a reply has at most once, with `cStat` and what is around it (receivedInvoice.R6). */
const ONCE = ["ultNSU", "maxNSU", "loteDistDFeInt"];
const HOUR = 3600;
const STATUS = /^[0-9]{3}$/u;
const AUTH = /^(?:28[0-6]|47[23]|593)$/u;
const BAD_TAX_ID = /^(?:489|490)$/u;
const BAD_KEY = /^(?:236|61[4-9]|632|64[01]|65[34])$/u;

/** One of the three queries. `field` is the argument it is about. */
interface Query {
  readonly fn: string;
  readonly xml: string;
  readonly field: string;
}

/** The `retDistDFeInt` of a reply, and its documents: none for 137 and 217. */
interface Answer {
  readonly answer: Element;
  readonly documents: ReceivedDocument[];
}

function upstream(fn: string, rule: string, what: string): BrasilInterfaceApiError {
  return new BrasilInterfaceApiError("upstream", fn, `${fn}: ${what}`, { rule });
}

/** The address, or `invalid_argument` for any address out of the closed list (receivedInvoice.R1). */
function addressOf(
  fn: string,
  environment: unknown,
  options: ReceivedInvoiceOptions | null | undefined,
): { client: Client; code: string; serverCaPem: string | undefined } {
  const rule = "receivedInvoice.R1";
  const known = ENVIRONMENTS.get(environment as string);
  if (known === undefined) {
    throw badArgument(fn, "environment", rule, "environment must be production or test");
  }
  const given = optionsOf(fn, options, OWN_OPTIONS);
  const client = clientOf(fn, known.root, given, OWN_OPTIONS);
  const baseUrl = given.baseUrl ?? undefined;
  const serverCaPem = given.serverCaPem ?? undefined;
  if (baseUrl !== undefined && !FAKE_SERVER.test(baseUrl)) {
    throw badArgument(fn, "baseUrl", rule, "baseUrl must be https://127.0.0.1:<port>/");
  }
  if ((baseUrl === undefined) !== (serverCaPem === undefined)) {
    throw badArgument(fn, "serverCaPem", rule, "baseUrl and serverCaPem go together");
  }
  return { client, code: known.code, serverCaPem };
}

/** Refuses a request that is null or not an object (receivedInvoice.R3). */
function checkRequest(fn: string, given: unknown): void {
  if (Object.prototype.toString.call(given) !== "[object Object]") {
    throw badArgument(fn, "request", "receivedInvoice.R3", "request must be an object");
  }
}

/** The `CNPJ` or `CPF` element (receivedInvoice.R3). */
function taxIdXml(fn: string, taxId: string): string {
  const cnpj = cnpjOf(taxId);
  // The check digits of an all-zero CNPJ are right, but no company has it. `cpfOf` refuses eleven equal digits.
  if (cnpj !== undefined && !ZEROS.test(cnpj)) {
    return `<CNPJ>${cnpj}</CNPJ>`;
  }
  const cpf = cpfOf(taxId);
  if (cpf === undefined) {
    throw badInput(fn, "taxId", "receivedInvoice.R3", "taxId is not a valid CNPJ or CPF");
  }
  return `<CPF>${cpf}</CPF>`;
}

function stateXml(fn: string, stateCode: string | null | undefined): string {
  if (stateCode === undefined || stateCode === null) {
    return "";
  }
  if (typeof stateCode !== "string" || !STATE.test(stateCode)) {
    throw badArgument(
      fn,
      "stateCode",
      "receivedInvoice.R3",
      "stateCode must be the IBGE code of a state",
    );
  }
  return `<cUFAutor>${stateCode}</cUFAutor>`;
}

function nsuOf(fn: string, field: string, value: string): string {
  if (typeof value !== "string" || !NSU.test(value)) {
    throw badArgument(fn, field, "receivedInvoice.R3", `${field} must be text of 1 to 15 digits`);
  }
  return value.padStart(15, "0");
}

/** Sends one query and reads the status of the reply (receivedInvoice.R4, receivedInvoice.R6). */
async function ask(
  { fn, xml, field }: Query,
  { certificatePem, privateKeyPem, taxId, environment, stateCode }: ReceivedInvoiceRequest,
  options: ReceivedInvoiceOptions | undefined,
): Promise<Answer> {
  const { client, code, serverCaPem } = addressOf(fn, environment ?? "production", options);
  const tls = tlsOf(fn, certificatePem, privateKeyPem, serverCaPem);
  // Every value here has passed a pattern of digits and capital letters, so none needs an escape.
  const body = [
    `<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="${SOAP}"><soap:Body>`,
    `<nfeDistDFeInteresse xmlns="${WSDL}"><nfeDadosMsg><distDFeInt xmlns="${NFE}" versao="1.01">`,
    `<tpAmb>${code}</tpAmb>${stateXml(fn, stateCode)}${taxIdXml(fn, taxId)}${xml}`,
    "</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>",
  ].join("");
  const reply = await withTls(tls, (send) =>
    request(client, PATH, {
      method: "POST",
      headers: {
        accept: "text/xml",
        "content-type": "text/xml; charset=utf-8",
        // SOAP 1.1, section 6.1.1, wants this header.
        soapaction: `"${WSDL}/nfeDistDFeInteresse"`,
      },
      body,
      maxBody: MAX_REPLY,
      secret: true,
      send,
    }),
  );
  if (reply.status !== 200) {
    throw upstream(fn, "receivedInvoice.R6", `HTTP ${reply.status}`);
  }
  return answerOf(fn, field, reply.text);
}

/** The answer in a SOAP reply, else `upstream`. */
function answerOf(fn: string, field: string, text: string): Answer {
  const root = rootOf(text);
  const answer = elementAt(
    elementAt(
      elementAt(root !== null && isNamed(root, SOAP, "Envelope") ? root : null, SOAP, "Body"),
      WSDL,
      "nfeDistDFeInteresseResponse",
      "nfeDistDFeInteresseResult",
    ),
    NFE,
    "retDistDFeInt",
  );
  const status = textAt(answer, "cStat") ?? "";
  if (
    answer === null ||
    !STATUS.test(status) ||
    // A 656 counts whatever else is wrong: the caller must wait.
    (status !== "656" && ONCE.some((name) => childrenOf(answer, NFE, name).length > 1))
  ) {
    throw badShape(fn);
  }
  // A list has no "none", and `listSince` sends no key, so a 217 there is no answer to it.
  if (status === "137" || (status === "217" && field !== "afterNsu")) {
    return { answer, documents: [] };
  }
  if (status !== "138") {
    // A caller who lost the position can start again from the one of a 656 (NT 2014.002, 3.11.4.1).
    const last = status === "656" && field === "afterNsu" ? textAt(answer, "ultNSU")?.trim() : "";
    throw refusal(fn, field, status, last);
  }
  const batch = elementAt(answer, NFE, "loteDistDFeInt");
  const documents = batch === null ? [] : childrenOf(batch, NFE, "docZip");
  if (documents.length === 0 || documents.length > (field === "afterNsu" ? PAGE_SIZE : 1)) {
    throw badShape(fn);
  }
  return { answer, documents: documents.map(documentOf) };
}

function badShape(fn: string): BrasilInterfaceApiError {
  return upstream(fn, "receivedInvoice.R6", "the reply does not have the expected shape");
}

/** The error of a `cStat`, with our own text: the one of the server may quote the request (receivedInvoice.R6). */
function refusal(fn: string, field: string, status: string, last = ""): BrasilInterfaceApiError {
  const rule = "receivedInvoice.R6";
  const code = `${fn}: cStat ${status}`;
  if (status === "656") {
    return new BrasilInterfaceApiError(
      "rate_limited",
      fn,
      `${code}: too many queries, wait one hour${NSU.test(last) ? `; the last NSU is ${last}` : ""}`,
      { rule, retryAfter: HOUR },
    );
  }
  if (AUTH.test(status)) {
    return new BrasilInterfaceApiError("auth", fn, `${code}: the certificate was refused`, {
      rule,
    });
  }
  if (BAD_TAX_ID.test(status)) {
    return badInput(fn, "taxId", rule, `cStat ${status}: the taxId was refused`);
  }
  // A code about an argument that the function does not have is no answer to it.
  if (status === "589" && field !== "key") {
    return badInput(fn, field, rule, `cStat ${status}: the NSU is over the last one`);
  }
  if (BAD_KEY.test(status) && field === "key") {
    return badInput(fn, "key", rule, `cStat ${status}: no invoice is given for this key`);
  }
  return upstream(fn, rule, `cStat ${status}: the query was refused`);
}

/** The one document of an answer, or null. One that says it is not the one asked is `upstream` (receivedInvoice.R6). */
function oneOf(
  fn: string,
  [document]: readonly ReceivedDocument[],
  isAsked: (document: ReceivedDocument) => boolean,
): ReceivedDocument | null {
  if (document !== undefined && !isAsked(document)) {
    throw badShape(fn);
  }
  return document ?? null;
}

/** An NSU of the reply, else `upstream`. */
function nsuAt(fn: string, answer: Element, name: string): string {
  const nsu = textAt(answer, name)?.trim() ?? "";
  if (!NSU.test(nsu)) {
    throw badShape(fn);
  }
  return nsu;
}

/**
 * The next documents after an NSU, at most 50. Keep `lastNsu` and send it as the next `afterNsu`. When `hasMore` is
 * false, wait one hour: a call before that, or out of order, blocks the CNPJ for one hour, and each call during the
 * block starts the hour again. After 60 days without a call the service stops giving NSU to the CNPJ, and what came in
 * between never gets one (receivedInvoice.R7).
 */
export async function listSince(
  query: ListSinceRequest,
  options?: ReceivedInvoiceOptions,
): Promise<ReceivedInvoicePage> {
  const fn = "receivedInvoice.listSince";
  const field = "afterNsu";
  checkRequest(fn, query);
  const after = nsuOf(fn, field, query.afterNsu ?? "0");
  const xml = `<distNSU><ultNSU>${after}</ultNSU></distNSU>`;
  const { answer, documents } = await ask({ fn, field, xml }, query, options);
  const lastNsu = nsuAt(fn, answer, "ultNSU");
  const maxNsu = nsuAt(fn, answer, "maxNSU");
  // Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
  const hasMore = documents.length > 0 && Number(lastNsu) < Number(maxNsu);
  return { documents, lastNsu, maxNsu, hasMore };
}

/** The document of one NSU, or null. The service allows 20 calls an hour (receivedInvoice.R7). */
export async function getByNsu(
  query: GetByNsuRequest,
  options?: ReceivedInvoiceOptions,
): Promise<ReceivedDocument | null> {
  const fn = "receivedInvoice.getByNsu";
  const field = "nsu";
  checkRequest(fn, query);
  const asked = nsuOf(fn, field, query.nsu);
  const xml = `<consNSU><NSU>${asked}</NSU></consNSU>`;
  const { documents } = await ask({ fn, field, xml }, query, options);
  return oneOf(fn, documents, ({ nsu }) => nsu === null || Number(nsu) === Number(asked));
}

/** The invoice of one key, or null. The service allows 20 calls an hour (receivedInvoice.R7). */
export async function getByKey(
  query: GetByKeyRequest,
  options?: ReceivedInvoiceOptions,
): Promise<ReceivedDocument | null> {
  const fn = "receivedInvoice.getByKey";
  const field = "key";
  checkRequest(fn, query);
  const key = nfeKeyOf(query.key);
  if (key?.slice(20, 22) !== MODEL) {
    throw badInput(fn, field, "receivedInvoice.R3", "key is not a valid NF-e key of model 55");
  }
  const xml = `<consChNFe><chNFe>${key}</chNFe></consChNFe>`;
  const { documents } = await ask({ fn, field, xml }, query, options);
  return oneOf(fn, documents, (document) => document.key === null || document.key === key);
}
