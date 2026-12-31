import { childrenOf, type Element, elementAt, rootOf, textOf } from "../xml.js";
import { gunzip } from "./receivedInvoicePlatform.js";
import type { EventSummary, InvoiceSummary, ReceivedDocument } from "./receivedInvoiceTypes.js";

/** The namespace of the reply and of every document (receivedInvoice.R5). */
export const NFE = "http://www.portalfiscal.inf.br/nfe";

const XML_SPACES = /[ \t\r\n]+/gu;
/** With a length that is a multiple of 4. A group that repeats would overflow the stack on a long text. */
const BASE64 = /^[A-Za-z0-9+/]*={0,2}$/u;
const KEY = /^[0-9]{6}[0-9A-Z]{12}[0-9]{26}$/u;
/** The most `<` in one document (receivedInvoice.R5). */
const MAX_TAGS = 150_000;
const KEY_ID = "NFe";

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
const SUMMARY_STATUS = new Map<string | null, Status>([
  ["1", "authorized"],
  ["2", "denied"],
  ["3", "cancelled"],
]);

/** The text at a path of NF-e elements, or null when it is absent, empty or comes twice. */
export function textAt(from: Element | null, ...path: readonly string[]): string | null {
  const element = elementAt(from, NFE, ...path);
  return element === null ? null : textOf(element) || null;
}

/** A key, or null for a text of another shape (receivedInvoice.R8). */
function keyOf(text: string | null): string | null {
  return text !== null && KEY.test(text) ? text : null;
}

/** The fields, or null when one of them has no value (receivedInvoice.R9). */
function complete<T extends object>(fields: Partial<T>): T | null {
  return Object.values(fields).includes(null) ? null : (fields as T);
}

function invoiceOf(
  fields: Partial<Omit<InvoiceSummary, "status">>,
  status: Status | undefined,
): InvoiceSummary | null {
  const known = complete<Omit<InvoiceSummary, "status">>(fields);
  return known === null ? null : { ...known, status: status ?? null };
}

/** The `CNPJ` or the `CPF`. The layouts have one of them, so both is a field that comes twice. */
function taxIdAt(from: Element | null): string | null {
  const [name, second] = ["CNPJ", "CPF"].filter(
    (each) => from !== null && childrenOf(from, NFE, each).length > 0,
  );
  return name === undefined || second !== undefined ? null : textAt(from, name);
}

function readInvoice(root: Element): Content {
  const info = elementAt(root, NFE, "NFe", "infNFe");
  const issuer = elementAt(info, NFE, "emit");
  const id = info?.getAttribute("Id") ?? "";
  return {
    type: "invoice",
    key: keyOf(id.startsWith(KEY_ID) ? id.slice(KEY_ID.length) : null),
    invoice: invoiceOf(
      {
        issuerTaxId: taxIdAt(issuer),
        issuerName: textAt(issuer, "xNome"),
        issuedAt: textAt(info, "ide", "dhEmi"),
        total: textAt(info, "total", "ICMSTot", "vNF"),
      },
      PROTOCOL_STATUS.get(textAt(root, "protNFe", "infProt", "cStat")),
    ),
    event: null,
  };
}

function readInvoiceSummary(root: Element): Content {
  return {
    type: "invoiceSummary",
    key: keyOf(textAt(root, "chNFe")),
    invoice: invoiceOf(
      {
        issuerTaxId: taxIdAt(root),
        issuerName: textAt(root, "xNome"),
        issuedAt: textAt(root, "dhEmi"),
        total: textAt(root, "vNF"),
      },
      SUMMARY_STATUS.get(textAt(root, "cSitNFe")),
    ),
    event: null,
  };
}

function readEvent(root: Element): Content {
  const info = elementAt(root, NFE, "evento", "infEvento");
  return {
    type: "event",
    key: keyOf(textAt(info, "chNFe")),
    invoice: null,
    event: complete<EventSummary>({
      code: textAt(info, "tpEvento"),
      sequence: textAt(info, "nSeqEvento"),
      description: textAt(info, "detEvento", "descEvento"),
      occurredAt: textAt(info, "dhEvento"),
      // The protocol of the event itself: `detEvento` may have the one of the invoice.
      protocol: textAt(root, "retEvento", "infEvento", "nProt"),
    }),
  };
}

function readEventSummary(root: Element): Content {
  return {
    type: "eventSummary",
    key: keyOf(textAt(root, "chNFe")),
    invoice: null,
    event: complete<EventSummary>({
      code: textAt(root, "tpEvento"),
      sequence: textAt(root, "nSeqEvento"),
      description: textAt(root, "xEvento"),
      occurredAt: textAt(root, "dhEvento"),
      protocol: textAt(root, "nProt"),
    }),
  };
}

const READERS = new Map([
  ["nfeProc", readInvoice],
  ["resNFe", readInvoiceSummary],
  ["procEventoNFe", readEvent],
  ["resEvento", readEventSummary],
]);

function contentOf(root: Element): Content {
  const read = root.namespaceURI === NFE ? READERS.get(String(root.localName)) : undefined;
  return read === undefined ? { type: "other", key: null, invoice: null, event: null } : read(root);
}

/** The text of a `docZip`, or null for bad base64, gzip or UTF-8, or a text over the limit. */
function unzipped(base64: string | null): string | null {
  const text = base64?.replace(XML_SPACES, "") ?? "";
  if (text.length % 4 !== 0 || !BASE64.test(text)) {
    return null;
  }
  try {
    // A byte order mark stays in the text.
    return new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      gunzip(Buffer.from(text, "base64")),
    );
  } catch {
    return null;
  }
}

/** The document of one `docZip`. One that cannot be read is `unreadable` and never raises (receivedInvoice.R8). */
export function documentOf(zipped: Element): ReceivedDocument {
  const nsu = zipped.getAttribute("NSU");
  const schema = zipped.getAttribute("schema");
  const xml = unzipped(textOf(zipped));
  const root = xml === null ? null : rootOf(xml, MAX_TAGS);
  return root === null
    ? { nsu, schema, type: "unreadable", xml, key: null, invoice: null, event: null }
    : { nsu, schema, xml, ...contentOf(root) };
}
