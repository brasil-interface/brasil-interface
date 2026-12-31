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
const EVENT_INFO = /<infEvento Id.*?<\/infEvento>/u;
const REPLY_INFO = /<infEvento><cStat.*?<\/infEvento>/u;
const SCHEMA_ATTRIBUTE = / schema="[^"]+"/u;
const NAME = /<xNome>[^<]*/u;
/** The base64 of a gzip, without the `=` it ends with. */
const UNPADDED = [SUMMARY, `${SUMMARY} `, `${SUMMARY}\n `, `${SUMMARY}<!--x-->`]
  .map((xml) => gzipSync(xml).toString("base64"))
  .filter((text) => text.endsWith("="))[0]
  ?.replace(/[=]+$/u, "") as string;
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
    ["", null],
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
      { schema: null, type: "unreadable", xml: "<a>" },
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
  const deflated = gzipSync(SUMMARY).toString("base64");

  function followedBy(bytes: Buffer): string {
    return raw(Buffer.concat([gzipSync(SUMMARY), bytes]).toString("base64"));
  }

  it.each([
    ["bad base64", raw(`*${deflated}`)],
    ["a U+0085 in the base64", raw(`\u0085${deflated}`)],
    ["a U+2028 in the base64", raw(`\u2028${deflated}`)],
    ["base64 with no padding", raw(UNPADDED)],
    ["base64 cut short", raw(deflated.slice(0, 41))],
    ["no gzip", raw(Buffer.from(SUMMARY).toString("base64"))],
    ["gzip cut short", raw(deflated.slice(0, 80))],
    ["a zero after the gzip", followedBy(Buffer.alloc(1))],
    ["text after the gzip", followedBy(Buffer.from("x"))],
    ["a gzip after a zero", followedBy(Buffer.concat([Buffer.alloc(1), gzipSync("x")]))],
    ["nothing", raw("")],
    ["an element in the base64", raw(`${deflated}<x/>`)],
    ["text that is not UTF-8", zip(Buffer.from([0x3c, 0x61, 0x3e, 0xff, 0x3c, 0x2f, 0x61, 0x3e]))],
    ["UTF-16", zip(Buffer.from(`\uFEFF${SUMMARY}`, "utf16le"))],
    ["a gzip bomb", zip(`${SUMMARY}<!--${"x".repeat(1024 * 1024)}-->`)],
  ])("gives %s as unreadable, among good ones", async (_, zipped) => {
    const documents = await read(zip(EVENT), zipped as string, zip(INVOICE));
    expect(documents.map(({ type }) => type)).toEqual(["event", "unreadable", "invoice"]);
    expect(documents[1]).toEqual(UNREADABLE);
  });

  it("keeps the characters of XML 1.0 as sent, and reads its line endings", async () => {
    const xml = SUMMARY.replace(NAME, "<xNome>A\u0085B\u2028C\u2029D\r\nE\rF");
    expect(await read(zip(xml))).toMatchObject([
      { xml, invoice: { issuerName: "A\u0085B\u2028C\u2029D\nE\nF" } },
    ]);
  });

  it("takes a document of 1 MiB", async () => {
    const xml = SUMMARY + " ".repeat(1024 * 1024 - Buffer.byteLength(SUMMARY));
    expect(await read(zip(xml))).toMatchObject([{ type: "invoiceSummary" }]);
  });

  it.each([
    ["bad XML", "<resNFe>"],
    ["an entity nobody defines", SUMMARY.replace("&amp;", "&nbsp;")],
    ["an attribute with no quotes", SUMMARY.replace('"1.01"', "1.01")],
    ["no text", ""],
    ["a DOCTYPE", `<!DOCTYPE resNFe>${SUMMARY}`],
    ["an entity of its own", `<!DOCTYPE a [<!ENTITY e "x">]>${SUMMARY.replace("&amp;", "&e;")}`],
  ])("keeps the text of one with %s", async (_, xml) => {
    expect(await read(zip(EVENT), zip(xml), zip(INVOICE))).toMatchObject([
      { type: "event" },
      { ...UNREADABLE, xml },
      { type: "invoice" },
    ]);
  });

  it("joins the members of one gzip", async () => {
    const parts = [SUMMARY.slice(0, 90), SUMMARY.slice(90)].map((part) => gzipSync(part));
    const zipped = raw(Buffer.concat(parts).toString("base64"));
    expect(await read(zipped)).toMatchObject([{ type: "invoiceSummary", xml: SUMMARY }]);
  });
});

describe("documents with a bad field (R5, R8, R9)", () => {
  const ALL = [
    ["invoice", INVOICE, ["CNPJ", "xNome", "dhEmi", "vNF"]],
    ["invoiceSummary", SUMMARY, ["CNPJ", "xNome", "dhEmi", "vNF"]],
    ["event", EVENT, ["tpEvento", "nSeqEvento", "descEvento", "dhEvento"]],
    ["eventSummary", EVENT_SUMMARY, ["tpEvento", "nSeqEvento", "xEvento", "dhEvento", "nProt"]],
  ] as const;
  const cases = ALL.flatMap(([type, xml, names]) =>
    names.map((name) => [type, name, xml] as const),
  );

  it.each(cases)("gives null for the fields of an %s with a bad %s", async (type, name, xml) => {
    // The first one of the name is the one that counts in each sample.
    const element = new RegExp(`<${name}>([^<]*)</${name}>`, "u");
    const changed = ["", `<${name}/>`, "$&$&", `<${name}>$1<x/></${name}>`].map((by) =>
      xml.replace(element, by),
    );
    expect(await read(...changed.map((each) => zip(each)))).toEqual(
      changed.map((each) => ({ ...UNREADABLE, type, xml: each, key: KEY })),
    );
  });

  it("wants the protocol of the event itself", async () => {
    const xml = EVENT.replace(EVENT_REPLY, "");
    expect(await read(zip(xml))).toEqual([{ ...UNREADABLE, type: "event", xml, key: KEY }]);
  });

  it("refuses an issuer with both a CNPJ and a CPF", async () => {
    const xml = SUMMARY.replace("<CNPJ>", "<CPF>12345678909</CPF><CNPJ>");
    expect(await read(zip(xml))).toMatchObject([
      { type: "invoiceSummary", key: KEY, invoice: null },
    ]);
  });

  it.each([
    ["invoice", INVOICE],
    ["invoiceSummary", SUMMARY],
    ["event", EVENT],
    ["eventSummary", EVENT_SUMMARY],
  ])("gives a null key to an %s with a key of another shape", async (type, xml) => {
    const [good] = await read(zip(xml));
    const changed = [KEY.slice(1), `${KEY}1`, `A${KEY.slice(1)}`, KEY.replace("112223", "11222a")];
    const documents = changed.map((key) => xml.replace(KEY, key));
    expect(await read(...documents.map((each) => zip(each)))).toEqual(
      documents.map((each) => ({ ...good, type, xml: each, key: null })),
    );
  });

  it("gives a null key when there is none", async () => {
    const documents = [
      INVOICE.replace(ID_ATTRIBUTE, ""),
      INVOICE.replace("<NFe>", '<NFe xmlns="urn:another">'),
      SUMMARY.replace(KEY, ""),
    ];
    expect(await read(...documents.map((each) => zip(each)))).toMatchObject([
      { type: "invoice", key: null, invoice: { total: "10.00" } },
      { type: "invoice", key: null, invoice: null },
      { type: "invoiceSummary", key: null, invoice: { total: "1234.50" } },
    ]);
  });

  it.each(["", "nfe", "CTe", "xNFe"])(
    "gives a null key to an Id that starts with %j",
    async (start) => {
      const xml = INVOICE.replace(`Id="NFe`, `Id="${start}`);
      expect(await read(zip(xml))).toMatchObject([
        { type: "invoice", xml, key: null, invoice: { total: "10.00" } },
      ]);
    },
  );

  it.each([
    ["invoice", INVOICE, ["NFe", "infNFe", "ide", "emit", "total", "ICMSTot"]],
    ["event", EVENT, ["evento", "detEvento", "retEvento"]],
  ] as const)(
    "gives null for the fields of an %s with a path that comes twice",
    async (type, xml, names) => {
      const changed = names.map((name) =>
        xml.replace(new RegExp(`<${name}[ >].*?</${name}>`, "u"), "$&$&"),
      );
      // The two `infEvento` are in different parents, each with its own path.
      if (type === "event") {
        changed.push(...[EVENT_INFO, REPLY_INFO].map((info) => xml.replace(info, "$&$&")));
      }
      for (const each of changed) {
        expect(each).not.toBe(xml);
      }
      expect(await read(...changed.map((each) => zip(each)))).toMatchObject(
        changed.map((each) => ({ type, xml: each, invoice: null, event: null })),
      );
    },
  );

  it.each(["protNFe", "infProt", "cStat"])("gives a null status for %s twice", async (name) => {
    const xml = INVOICE.replace(new RegExp(`<${name}[ >].*</${name}>`, "u"), "$&$&");
    expect(await read(zip(xml))).toMatchObject([
      { type: "invoice", key: KEY, invoice: { total: "10.00", status: null } },
    ]);
  });

  it("gives a null key when it comes twice", async () => {
    const twice = [SUMMARY, EVENT, EVENT_SUMMARY].map((xml) =>
      xml.replace(`<chNFe>${KEY}</chNFe>`, "$&$&"),
    );
    expect(await read(...twice.map((xml) => zip(xml)))).toMatchObject([
      { key: null, invoice: { total: "1234.50" } },
      { key: null, event: { code: "110111" } },
      { key: null, event: { code: "110110" } },
    ]);
  });

  it("takes U+FFFD as any other character", async () => {
    const xml = SUMMARY.replace("Inventada", "Inventad\uFFFD");
    const [good] = await read(zip(SUMMARY));
    expect(await read(zip(xml))).toEqual([
      { ...good, xml, invoice: { ...good?.invoice, issuerName: "Empresa Inventad\uFFFD & Cia" } },
    ]);
  });

  it.each([
    ["an attribute with no quotes", SUMMARY.replace('"1.01"', "1.01")],
    ["an entity nobody defines", SUMMARY.replace("&amp;", "&nbsp;")],
    ["no end", SUMMARY.replace("</resNFe>", "")],
  ])("still refuses %s next to a U+FFFD", async (_, bad) => {
    const xml = bad.replace("Inventada", "Inventad\uFFFD");
    expect(await read(zip(xml))).toEqual([{ ...UNREADABLE, xml }]);
  });

  it("joins text and CDATA, without comments", async () => {
    const xml = SUMMARY.replace(
      "Empresa Inventada &amp; Cia",
      "Um <!-- x --><![CDATA[& <Dois>]]> C",
    );
    expect(await read(zip(xml))).toMatchObject([{ invoice: { issuerName: "Um & <Dois> C" } }]);
  });
});
