import { type Element, elementAt, rootOf } from "../xml.js";
import { gunzip } from "./receivedInvoicePlatform.js";
import type { EventSummary, InvoiceSummary, ReceivedDocument } from "./receivedInvoiceTypes.js";

/** The namespace of the reply and of every document (receivedInvoice.R5). */
export const NFE = "http://www.portalfiscal.inf.br/nfe";

const XML_SPACES = /[ \t\r\n]+/gu;
const BASE64 = /^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/u;
const KEY = /^[0-9]{6}[0-9A-Z]{12}[0-9]{26}$/u;
const KEY_ID = /^NFe/u;

type Status = InvoiceSummary["status"];
type Content = Pick<ReceivedDocument, "type" | "key" | "invoice" | "event">;
type Partial<T> = { [K in keyof T]: T[K] | null };

/** The `cStat` of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3. */
const PROTOCOL_STATUS = new Map<string | null, Status>([
  ["100", "authorized"],
  ["150", "authorized"],
  ["101", "cancelled"],
  ["151", "cancelled"],
  ["110", "denied"],
  ["301", "denied"],
  ["302", "denied"],
  ["303", "denied"],
]);
/** The `cSitNFe` of a summary: NT 2014.002, 3.11.1. */
const SUMMARY_STATUS = new Map<string, Status>([
  ["1", "authorized"],
  ["2", "denied"],
  ["3", "cancelled"],
]);

/** The text at a path of NF-e elements, or null when it is absent or empty. */
export function textAt(from: Element | null, ...path: readonly string[]): string | null {
  return elementAt(from, NFE, ...path)?.textContent || null;
}

function isComplete<T extends object>(fields: Partial<T>): fields is T {
  return !Object.values(fields).includes(null);
}

/** The content, or null when a required field is not there (receivedInvoice.R8). */
function invoiceContent(
  type: "invoice" | "invoiceSummary",
  key: string | null,
  fields: Partial<Omit<InvoiceSummary, "status">>,
  status: Status,
): Content | null {
  return key !== null && KEY.test(key) && isComplete<Omit<InvoiceSummary, "status">>(fields)
    ? { type, key, invoice: { ...fields, status }, event: null }
    : null;
}

function eventContent(
  type: "event" | "eventSummary",
  key: string | null,
  event: Partial<EventSummary>,
): Content | null {
  return key !== null && KEY.test(key) && isComplete<EventSummary>(event)
    ? { type, key, invoice: null, event }
    : null;
}

function readInvoice(root: Element): Content | null {
  const info = elementAt(root, NFE, "NFe", "infNFe");
  const issuer = elementAt(info, NFE, "emit");
  return invoiceContent(
    "invoice",
    info?.getAttribute("Id")?.replace(KEY_ID, "") ?? null,
    {
      issuerTaxId: textAt(issuer, "CNPJ") ?? textAt(issuer, "CPF"),
      issuerName: textAt(issuer, "xNome"),
      issuedAt: textAt(info, "ide", "dhEmi"),
      total: textAt(info, "total", "ICMSTot", "vNF"),
    },
    PROTOCOL_STATUS.get(textAt(root, "protNFe", "infProt", "cStat")) ?? null,
  );
}

function readInvoiceSummary(root: Element): Content | null {
  const status = textAt(root, "cSitNFe");
  return status === null
    ? null
    : invoiceContent(
        "invoiceSummary",
        textAt(root, "chNFe"),
        {
          issuerTaxId: textAt(root, "CNPJ") ?? textAt(root, "CPF"),
          issuerName: textAt(root, "xNome"),
          issuedAt: textAt(root, "dhEmi"),
          total: textAt(root, "vNF"),
        },
        SUMMARY_STATUS.get(status) ?? null,
      );
}

function readEvent(root: Element): Content | null {
  const info = elementAt(root, NFE, "evento", "infEvento");
  return eventContent("event", textAt(info, "chNFe"), {
    code: textAt(info, "tpEvento"),
    sequence: textAt(info, "nSeqEvento"),
    description: textAt(info, "detEvento", "descEvento"),
    occurredAt: textAt(info, "dhEvento"),
    // The protocol of the event itself: `detEvento` may have the one of the invoice.
    protocol: textAt(root, "retEvento", "infEvento", "nProt"),
  });
}

function readEventSummary(root: Element): Content | null {
  return eventContent("eventSummary", textAt(root, "chNFe"), {
    code: textAt(root, "tpEvento"),
    sequence: textAt(root, "nSeqEvento"),
    description: textAt(root, "xEvento"),
    occurredAt: textAt(root, "dhEvento"),
    protocol: textAt(root, "nProt"),
  });
}

const READERS = new Map([
  ["nfeProc", readInvoice],
  ["resNFe", readInvoiceSummary],
  ["procEventoNFe", readEvent],
  ["resEvento", readEventSummary],
]);

function contentOf(root: Element): Content | null {
  const read = root.namespaceURI === NFE ? READERS.get(String(root.localName)) : undefined;
  return read === undefined ? { type: "other", key: null, invoice: null, event: null } : read(root);
}

/** The text of a `docZip`, or null for bad base64 or gzip, or a text over the limit. */
function unzipped(base64: string): string | null {
  const text = base64.replace(XML_SPACES, "");
  if (!BASE64.test(text)) {
    return null;
  }
  try {
    // A byte that is not UTF-8 becomes U+FFFD, which `rootOf` refuses. A byte order mark stays in the text.
    return gunzip(Buffer.from(text, "base64")).toString("utf8");
  } catch {
    return null;
  }
}

/** The document of one `docZip`. One that cannot be read is `unreadable` and never raises (receivedInvoice.R8). */
export function documentOf(zipped: Element): ReceivedDocument {
  const nsu = zipped.getAttribute("NSU");
  const schema = zipped.getAttribute("schema");
  const xml = unzipped(String(zipped.textContent));
  const root = xml === null ? null : rootOf(xml);
  const content = root === null ? null : contentOf(root);
  return content === null
    ? { nsu, schema, type: "unreadable", xml: null, key: null, invoice: null, event: null }
    : { nsu, schema, xml, ...content };
}
