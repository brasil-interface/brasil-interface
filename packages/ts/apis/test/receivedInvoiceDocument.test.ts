import { gzipSync } from "node:zlib";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { listSince, type ReceivedDocument } from "../src/domains/receivedInvoice.js";
import {
  answer,
  EVENT,
  EVENT_SUMMARY,
  INVOICE,
  ISSUER,
  KEY,
  NFE,
  raw,
  SUMMARY,
  TAX_ID,
  zip,
} from "./receivedInvoiceSamples.js";
import { certificatePem, company, FakeServer, serverRoot } from "./receivedInvoiceServer.js";

const server = new FakeServer();
beforeAll(() => server.start());
afterAll(() => server.stop());

/** The documents of a page that has these `docZip`. */
async function read(...zipped: string[]): Promise<readonly ReceivedDocument[]> {
  server.reply = { body: answer("138", zipped) };
  const { documents } = await listSince(
    { certificatePem, privateKeyPem: company.keyPem, taxId: TAX_ID },
    { baseUrl: server.baseUrl, serverCaPem: serverRoot.certPem },
  );
  return documents;
}

const PROTOCOL = /<protNFe.*<\/protNFe>/u;
const NSU_ATTRIBUTE = / NSU="[0-9]+"/u;
const CONTENT = />(?<text>[^<]+)</u;
const ID_ATTRIBUTE = / Id="[^"]+"/u;
const EVENT_REPLY = /<retEvento.*<\/retEvento>/u;
const SCHEMA_ATTRIBUTE = / schema="[^"]+"/u;
const NSU = "000000000000007";
const SCHEMA = "x_v1.01.xsd";
const UNREADABLE = {
  nsu: NSU,
  schema: SCHEMA,
  type: "unreadable",
  xml: null,
  key: null,
  invoice: null,
  event: null,
};

describe("documents (R8, R9)", () => {
  it("reads an invoice", async () => {
    expect(await read(zip(INVOICE))).toEqual([
      {
        nsu: NSU,
        schema: SCHEMA,
        type: "invoice",
        xml: INVOICE,
        key: KEY,
        invoice: {
          issuerTaxId: ISSUER,
          issuerName: "Empresa Inventada",
          issuedAt: "2026-12-01T10:00:00-03:00",
          total: "10.00",
          status: "authorized",
        },
        event: null,
      },
    ]);
  });

  it("reads the summary of an invoice", async () => {
    expect(await read(zip(SUMMARY))).toEqual([
      {
        nsu: NSU,
        schema: SCHEMA,
        type: "invoiceSummary",
        xml: SUMMARY,
        key: KEY,
        invoice: {
          issuerTaxId: ISSUER,
          issuerName: "Empresa Inventada & Cia",
          issuedAt: "2026-12-01T10:00:00-03:00",
          total: "1234.50",
          status: "authorized",
        },
        event: null,
      },
    ]);
  });

  it("reads an event and its summary", async () => {
    const occurredAt = "2026-12-02T10:00:00-03:00";
    expect(await read(zip(EVENT), zip(EVENT_SUMMARY))).toMatchObject([
      {
        type: "event",
        xml: EVENT,
        key: KEY,
        invoice: null,
        event: {
          code: "110111",
          sequence: "1",
          description: "Cancelamento",
          occurredAt,
          protocol: "135260000000002",
        },
      },
      {
        type: "eventSummary",
        xml: EVENT_SUMMARY,
        key: KEY,
        invoice: null,
        event: {
          code: "110110",
          sequence: "2",
          description: "Carta de Correcao",
          occurredAt,
          protocol: "135260000000003",
        },
      },
    ]);
  });

  it.each([
    [`<cteProc xmlns="${NFE}"/>`],
    ['<resNFe xmlns="urn:another"/>'],
    ["<resNFe/>"],
    ["<a>\u00e7</a>"],
  ])("gives %s as other", async (xml) => {
    expect(await read(zip(xml))).toEqual([{ ...UNREADABLE, type: "other", xml }]);
  });

  it.each([
    ["100", "authorized"],
    ["150", "authorized"],
    ["101", "cancelled"],
    ["151", "cancelled"],
    ["110", "denied"],
    ["301", "denied"],
    ["302", "denied"],
    ["303", "denied"],
    ["999", null],
  ])("reads the protocol status %s", async (code, status) => {
    const xml = INVOICE.replace("<cStat>100<", `<cStat>${code}<`);
    expect(await read(zip(xml))).toMatchObject([{ type: "invoice", invoice: { status } }]);
  });

  it("gives a null status to an invoice with no protocol", async () => {
    const xml = INVOICE.replace(PROTOCOL, "");
    expect(await read(zip(xml))).toMatchObject([{ type: "invoice", invoice: { status: null } }]);
  });

  it.each([
    ["1", "authorized"],
    ["2", "denied"],
    ["3", "cancelled"],
    ["4", null],
  ])("reads the summary status %s", async (code, status) => {
    const xml = SUMMARY.replace("<cSitNFe>1<", `<cSitNFe>${code}<`);
    expect(await read(zip(xml))).toMatchObject([{ type: "invoiceSummary", invoice: { status } }]);
  });

  it("takes a CPF as the issuer, and keeps a byte order mark in the text", async () => {
    const [cnpj, cpf] = [`<CNPJ>${ISSUER}</CNPJ>`, "<CPF>12345678909</CPF>"];
    const xml = `\uFEFF${INVOICE.replace(cnpj, cpf)}`;
    const invoice = { issuerTaxId: "12345678909" };
    expect(await read(zip(xml), zip(SUMMARY.replace(cnpj, cpf)))).toMatchObject([
      { type: "invoice", xml, invoice },
      { type: "invoiceSummary", invoice },
    ]);
  });

  it("gives a null NSU when there is none", async () => {
    const zipped = zip(SUMMARY).replace(NSU_ATTRIBUTE, "");
    expect(await read(zipped)).toMatchObject([{ nsu: null, type: "invoiceSummary" }]);
  });

  it("gives a null schema when there is none, and still reads the document", async () => {
    const zipped = [zip(SUMMARY), zip("<a>")].map((text) => text.replace(SCHEMA_ATTRIBUTE, ""));
    expect(await read(...zipped)).toMatchObject([
      { schema: null, type: "invoiceSummary", key: KEY, xml: SUMMARY },
      { schema: null, type: "unreadable", xml: null },
    ]);
  });

  it("reads a document as UTF-8 whatever encoding it declares", async () => {
    const xml = `<?xml version="1.0" encoding="ISO-8859-1"?>${SUMMARY.replace("&amp; Cia", "Irmãos")}`;
    expect(await read(zip(xml), zip(Buffer.from(xml, "latin1")))).toMatchObject([
      { type: "invoiceSummary", xml, invoice: { issuerName: "Empresa Inventada Irmãos" } },
      { type: "unreadable", xml: null },
    ]);
  });

  it("takes base64 in lines, and up to 50 documents in order", async () => {
    const lines = zip(SUMMARY).replace(CONTENT, (_, text: string) => {
      return `>\r\n\t ${text.replace(/.{20}/gu, "$&\r\n")} <`;
    });
    const zipped = Array.from({ length: 50 }, (_, i) =>
      lines.replace(NSU, String(i + 1).padStart(15, "0")),
    );
    const documents = await read(...zipped);
    expect(documents.map(({ nsu, type }) => [Number(nsu), type])).toEqual(
      Array.from({ length: 50 }, (_, i) => [i + 1, "invoiceSummary"]),
    );
  });
});

describe("documents that cannot be read (R5, R8)", () => {
  function without(xml: string, name: string): string {
    return xml.replace(new RegExp(`<${name}>[^<]*</${name}>`, "u"), "");
  }

  const deflated = gzipSync(SUMMARY).toString("base64");

  it.each([
    ["bad base64", raw(`*${deflated}`)],
    ["base64 cut short", raw(deflated.slice(0, 41))],
    ["no gzip", raw(Buffer.from(SUMMARY).toString("base64"))],
    ["gzip cut short", raw(deflated.slice(0, 80))],
    ["nothing", raw("")],
    ["bad XML", zip("<resNFe>")],
    ["text that is not UTF-8", zip(Buffer.from([0x3c, 0x61, 0x3e, 0xff, 0x3c, 0x2f, 0x61, 0x3e]))],
    ["an entity nobody defines", zip(SUMMARY.replace("&amp;", "&nbsp;"))],
    ["an attribute with no quotes", zip(SUMMARY.replace('"1.01"', "1.01"))],
    ["UTF-16", zip(Buffer.from(`\uFEFF${SUMMARY}`, "utf16le"))],
    ["a DOCTYPE", zip(`<!DOCTYPE resNFe>${SUMMARY}`)],
    [
      "an entity of its own",
      zip(`<!DOCTYPE a [<!ENTITY e "x">]>${SUMMARY.replace("&amp;", "&e;")}`),
    ],
    ["a gzip bomb", zip(`${SUMMARY}<!--${"x".repeat(5 * 1024 * 1024)}-->`)],
    ["a bad key", zip(SUMMARY.replace(KEY, KEY.slice(1)))],
    ["no Id", zip(INVOICE.replace(ID_ATTRIBUTE, ""))],
    ["an invoice of another namespace", zip(INVOICE.replace("<NFe>", '<NFe xmlns="urn:another">'))],
    ...["chNFe", "CNPJ", "xNome", "dhEmi", "vNF", "cSitNFe"].map((name) => [
      `a summary with no ${name}`,
      zip(without(SUMMARY, name)),
    ]),
    ...["chNFe", "tpEvento", "nSeqEvento", "xEvento", "dhEvento", "nProt"].map((name) => [
      `an event summary with no ${name}`,
      zip(without(EVENT_SUMMARY, name)),
    ]),
    ["an event with no reply", zip(EVENT.replace(EVENT_REPLY, ""))],
  ])("gives %s as unreadable, among good ones", async (_, zipped) => {
    const documents = await read(zip(EVENT), zipped as string, zip(INVOICE));
    expect(documents.map(({ type }) => type)).toEqual(["event", "unreadable", "invoice"]);
    expect(documents[1]).toEqual(UNREADABLE);
  });

  it("takes a document of 5 MiB", async () => {
    const xml = SUMMARY + " ".repeat(5 * 1024 * 1024 - Buffer.byteLength(SUMMARY));
    expect(await read(zip(xml))).toMatchObject([{ type: "invoiceSummary" }]);
  });
});
