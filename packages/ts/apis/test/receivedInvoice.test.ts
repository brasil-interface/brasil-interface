import { generateKeyPairSync } from "node:crypto";
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import type { BrasilInterfaceApiError } from "../src/errors.js";
import * as receivedInvoice from "../src/domains/receivedInvoice.js";
import { encryptedKey } from "./certificates.js";
import { answer, KEY, keyOf, SUMMARY, soap, TAX_ID, WSDL, zip } from "./receivedInvoiceSamples.js";
import {
  certificatePem,
  company,
  companyMiddle,
  FakeServer,
  failure,
  otherRoot,
  serverRoot,
  stranger,
} from "./receivedInvoiceServer.js";

/** `cStat`, and what is around it. */
const AROUND = [
  "soap:Body",
  "nfeDistDFeInteresseResponse",
  "nfeDistDFeInteresseResult",
  "retDistDFeInt",
  "cStat",
];
const LAST = /<ultNSU>.*<\/ultNSU>/u;
const MAX = /<maxNSU>.*<\/maxNSU>/u;
const FIRST_BYTES = /\n.{20}/u;
const { getByKey, getByNsu, listSince } = receivedInvoice;
const base = { certificatePem, privateKeyPem: company.keyPem, taxId: TAX_ID };
const server = new FakeServer();
const EMPTY = { documents: [], lastNsu: "000000000000007", maxNsu: "000000000000007" };

function options(change: object = {}): receivedInvoice.ReceivedInvoiceOptions {
  return { baseUrl: server.baseUrl, serverCaPem: serverRoot.certPem, ...change };
}

function list(change: object = {}, optionChange: object = {}): Promise<unknown> {
  return listSince({ ...base, ...change }, options(optionChange));
}

/** The same object with getters, which count the reads of each name. */
function watched<T extends object>(target: T, reads: Map<string, number>): T {
  const getters = Object.entries(target).map(([name, value]) => {
    function get(): unknown {
      reads.set(name, (reads.get(name) ?? 0) + 1);
      return value;
    }
    return [name, { enumerable: true, get }];
  });
  return Object.defineProperties({} as T, Object.fromEntries(getters));
}

/** The reply with one element changed, as `String.replace` does it. */
function withElement(reply: string, name: string, by: string): string {
  const changed = reply.replace(new RegExp(`<${name}[ >].*</${name}>`, "u"), by);
  if (changed === reply) {
    throw new Error(`the reply has no ${name}`);
  }
  return changed;
}

function refused(field: string): unknown[] {
  return ["invalid_input", "receivedInvoice.R6", field];
}

beforeAll(() => server.start());
afterAll(() => server.stop());
afterEach(() => vi.unstubAllEnvs());
beforeEach(() => {
  server.seen = [];
  server.reply = { body: answer("137") };
});

describe("the request (R2, R3, R4)", () => {
  function envelope(content: string): string {
    return [
      '<?xml version="1.0" encoding="utf-8"?>',
      '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>',
      '<nfeDistDFeInteresse xmlns="http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe">',
      '<nfeDadosMsg><distDFeInt xmlns="http://www.portalfiscal.inf.br/nfe" versao="1.01">',
      `${content}</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>`,
    ].join("");
  }

  it("sends distNSU with the certificate, and its intermediate one", async () => {
    await list();
    expect(server.seen).toHaveLength(1);
    expect(server.seen[0]).toMatchObject({
      line: "POST /NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx",
      client: company.name,
      headers: {
        "content-type": "text/xml; charset=utf-8",
        soapaction: `"${WSDL}/nfeDistDFeInteresse"`,
      },
      body: envelope(
        "<tpAmb>1</tpAmb><CNPJ>12ABC34501DE35</CNPJ><distNSU><ultNSU>000000000000000</ultNSU></distNSU>",
      ),
    });
  });

  it("sends consNSU", async () => {
    const request = { ...base, nsu: "42", environment: "test", stateCode: "35" } as const;
    await getByNsu({ ...request, taxId: "123.456.789-09" }, options());
    expect(server.seen.map(({ body }) => body)).toEqual([
      envelope(
        "<tpAmb>2</tpAmb><cUFAutor>35</cUFAutor><CPF>12345678909</CPF><consNSU><NSU>000000000000042</NSU></consNSU>",
      ),
    ]);
  });

  it("sends consChNFe", async () => {
    const key = `${KEY.slice(0, 4)} ${KEY.slice(4)}`;
    await getByKey({ ...base, taxId: "12.abc.345/01de-35", key }, options());
    expect(server.seen.map(({ body }) => body)).toEqual([
      envelope(
        `<tpAmb>1</tpAmb><CNPJ>12ABC34501DE35</CNPJ><consChNFe><chNFe>${KEY}</chNFe></consChNFe>`,
      ),
    ]);
  });

  it("takes a null environment, afterNsu and stateCode as none", async () => {
    await list({ environment: null, afterNsu: null, stateCode: null });
    await list();
    expect(server.seen[0]?.body).toBe(server.seen[1]?.body);
  });

  it.each([null, undefined, "text", 1, []])("refuses the request %j", async (request) => {
    for (const run of [listSince, getByNsu, getByKey]) {
      const got = await failure(() => run(request as never, options()));
      expect(got).toEqual(["invalid_argument", "receivedInvoice.R3", "request"]);
    }
    expect(server.seen).toEqual([]);
  });

  it("reads each field once", async () => {
    const request = { ...base, environment: "test", stateCode: "35" } as const;
    const given = options({ timeout: 5000, userAgent: "x" });
    const calls = [
      [listSince, { ...request, afterNsu: "1" }],
      [getByNsu, { ...request, nsu: "1" }],
      [getByKey, { ...request, key: KEY }],
    ] as const;
    for (const [run, fields] of calls) {
      const reads = new Map<string, number>();
      await run(watched(fields, reads) as never, watched(given, reads));
      const names = [...Object.keys(fields), ...Object.keys(given)];
      expect(reads).toEqual(new Map(names.map((name) => [name, 1])));
    }
  });

  it("takes one file with the key and the certificates", async () => {
    const pem = `Bag Attributes\n${company.keyPem}Bag Attributes\n${certificatePem}`;
    await list({ certificatePem: pem, privateKeyPem: pem });
    expect(server.seen[0]?.client).toBe(company.name);
  });

  // The TLS itself does not see that a key of another type is not the one of the certificate.
  const rsaKey = generateKeyPairSync("rsa", { modulusLength: 2048 })
    .privateKey.export({ type: "pkcs8", format: "pem" })
    .toString();
  const broken = company.certPem + companyMiddle.certPem.replace(FIRST_BYTES, "\nAAAA");
  it.each([
    [{ certificatePem: "" }, "certificatePem"],
    [{ certificatePem: "not PEM" }, "certificatePem"],
    [{ certificatePem: Buffer.from(company.certPem) }, "certificatePem"],
    [{ certificatePem: broken }, "certificatePem"],
    [{ privateKeyPem: "not PEM" }, "privateKeyPem"],
    [{ privateKeyPem: company.key }, "privateKeyPem"],
    [{ privateKeyPem: company.certPem }, "privateKeyPem"],
    [{ privateKeyPem: encryptedKey(company) }, "privateKeyPem"],
    [{ privateKeyPem: stranger.keyPem }, "privateKeyPem"],
    [{ privateKeyPem: rsaKey }, "privateKeyPem"],
  ])("refuses a bad certificate or key %#", async (change, field) => {
    expect(await failure(() => list(change))).toEqual([
      "invalid_argument",
      "receivedInvoice.R2",
      field,
    ]);
    expect(server.seen).toEqual([]);
  });

  it.each([
    [{ taxId: "12ABC34501DE36" }, "invalid_input", "taxId"],
    [{ taxId: "11111111111" }, "invalid_input", "taxId"],
    [{ taxId: "" }, "invalid_input", "taxId"],
    [{ taxId: "00000000000000" }, "invalid_input", "taxId"],
    [{ taxId: "00.000.000/0000-00" }, "invalid_input", "taxId"],
    [{ taxId: "00000000000" }, "invalid_input", "taxId"],
    [{ taxId: 12_345_678_909 }, "invalid_input", "taxId"],
    [{ afterNsu: "" }, "invalid_argument", "afterNsu"],
    [{ afterNsu: "1234567890123456" }, "invalid_argument", "afterNsu"],
    [{ afterNsu: "-1" }, "invalid_argument", "afterNsu"],
    [{ afterNsu: 1 }, "invalid_argument", "afterNsu"],
    [{ stateCode: "20" }, "invalid_argument", "stateCode"],
    [{ stateCode: "SP" }, "invalid_argument", "stateCode"],
    [{ stateCode: 35 }, "invalid_argument", "stateCode"],
  ])("refuses %j", async (change, kind, field) => {
    expect(await failure(() => list(change))).toEqual([kind, "receivedInvoice.R3", field]);
    expect(server.seen).toEqual([]);
  });

  it.each([keyOf("65"), `${KEY.slice(0, 43)}x`, KEY.slice(1), ""])(
    "refuses the key %j",
    async (key) => {
      expect(await failure(() => getByKey({ ...base, key }, options()))).toEqual([
        "invalid_input",
        "receivedInvoice.R3",
        "key",
      ]);
      expect(server.seen).toEqual([]);
    },
  );
});

describe("the options (R1)", () => {
  it("refuses an option it does not have", async () => {
    const got = await failure(() => list({}, { rejectUnauthorized: false }));
    expect(got).toEqual(["invalid_argument", "C-OPT-1", "rejectUnauthorized"]);
  });

  it("always checks the certificate of the server", async () => {
    vi.stubEnv("NODE_TLS_REJECT_UNAUTHORIZED", "0");
    const got = await failure(() => list({}, { serverCaPem: otherRoot.certPem }));
    expect(got).toEqual(["network", "C-ERR-2", null]);
    expect(server.seen).toEqual([]);
  });
});

describe("the reply (R4, R5, R6)", () => {
  function byNsu(): Promise<unknown> {
    return getByNsu({ ...base, nsu: "7" }, options());
  }

  function byKey(): Promise<unknown> {
    return getByKey({ ...base, key: KEY }, options());
  }

  it("gives an empty page or none for 137", async () => {
    expect(await list()).toEqual({ ...EMPTY, hasMore: false });
    expect(await byNsu()).toBeNull();
    expect(await byKey()).toBeNull();
  });

  it("has no more after a 137, whatever its numbers", async () => {
    server.reply = { body: answer("137", [], { last: "7", max: "9" }) };
    expect(await list()).toEqual({ documents: [], lastNsu: "7", maxNsu: "9", hasMore: false });
  });

  it("gives none for 217, which is no answer to a list", async () => {
    server.reply = { body: answer("217") };
    expect(await byNsu()).toBeNull();
    expect(await byKey()).toBeNull();
    expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
  });

  it("gives the one document of an NSU or a key", async () => {
    server.reply = { body: answer("138", [zip(SUMMARY)]) };
    expect(await byNsu()).toMatchObject({ type: "invoiceSummary", key: KEY });
    expect(await byKey()).toMatchObject({ type: "invoiceSummary", key: KEY });
  });

  it("compares the NSU as a number, and takes a document that does not say which it is", async () => {
    server.reply = { body: answer("138", [zip(SUMMARY, "7")]) };
    expect(await byNsu()).toMatchObject({ nsu: "7" });
    server.reply = { body: answer("138", [zip("<a>").replace(' NSU="000000000000007"', "")]) };
    expect(await byNsu()).toMatchObject({ nsu: null, type: "unreadable" });
    expect(await byKey()).toMatchObject({ key: null, type: "unreadable" });
  });

  it.each(["0x7", "7.0", "7e0", " 7", "+7", "", "\u0667"])(
    "refuses a document of the NSU %j, which is no number of digits",
    async (nsu) => {
      server.reply = { body: answer("138", [zip(SUMMARY, nsu)]) };
      expect(await failure(byNsu)).toEqual(["upstream", "receivedInvoice.R6", null]);
    },
  );

  it("refuses a document of another NSU or key", async () => {
    server.reply = { body: answer("138", [zip(SUMMARY, "000000000000008")]) };
    expect(await failure(byNsu)).toEqual(["upstream", "receivedInvoice.R6", null]);
    expect(await byKey()).toMatchObject({ key: KEY });
    server.reply = { body: answer("138", [zip(SUMMARY.replace(KEY, keyOf("65")))]) };
    expect(await failure(byKey)).toEqual(["upstream", "receivedInvoice.R6", null]);
    expect(await byNsu()).toMatchObject({ key: keyOf("65") });
  });

  it.each([
    ["000000000000007", "000000000000008", true],
    ["000000000000009", "000000000000010", true],
    ["9", "10", true],
    ["000000000000008", "000000000000008", false],
  ])("reads the position %s of %s", async (last, max, hasMore) => {
    server.reply = { body: answer("138", [zip(SUMMARY)], { last, max }) };
    expect(await list()).toMatchObject({ lastNsu: last, maxNsu: max, hasMore });
  });

  it("gives the position as sent, without the spaces around it", async () => {
    const position = { last: "\n 0042\t", max: " 43 " };
    for (const reply of [answer("138", [zip(SUMMARY)], position), answer("137", [], position)]) {
      server.reply = { body: reply };
      expect(await list()).toMatchObject({ lastNsu: "0042", maxNsu: "43" });
    }
    for (const other of ["\u00A0", "\u0085", "\u2028"]) {
      server.reply = { body: answer("137", [], { last: `42${other}`, max: "43" }) };
      expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
    }
    server.reply = { body: `\uFEFF${answer("137", [], position)}` };
    expect(await list()).toMatchObject({ lastNsu: "0042", maxNsu: "43" });
  });

  it("keeps the meaning of a reply with U+FFFD in its motive", async () => {
    function marked(...args: Parameters<typeof answer>): { body: string } {
      return { body: answer(...args).replace("server motive", "server motive \uFFFD") };
    }
    server.reply = marked("137");
    expect(await list()).toEqual({ ...EMPTY, hasMore: false });
    server.reply = marked("138", [zip(SUMMARY)]);
    expect(await list()).toMatchObject({ documents: [{ key: KEY }] });
    server.reply = marked("656");
    expect(await failure(() => list())).toEqual(["rate_limited", "receivedInvoice.R6", null]);
    server.reply = { body: marked("656").body.replace("</xMotivo>", "") };
    expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
  });

  it("says to wait one hour for 656", async () => {
    server.reply = { body: answer("656") };
    const error: BrasilInterfaceApiError = await list().then(
      () => Promise.reject(new Error("no error was raised")),
      (raised) => raised,
    );
    expect(error).toMatchObject({ kind: "rate_limited", retryAfter: 3600 });
    expect(error.message).toContain("cStat 656");
    expect(await failure(() => list())).toEqual(["rate_limited", "receivedInvoice.R6", null]);
  });

  it.each([
    ["000000000000042", "; the last NSU is 000000000000042"],
    ["7", "; the last NSU is 7"],
    ["", ""],
    ["1234567890123456", ""],
    ["12ABC34501DE35", ""],
  ])("gives the position %j of a 656 to a list only", async (last, shown) => {
    server.reply = { body: answer("656", [], { last }) };
    const messages = await Promise.all(
      [list, byNsu, byKey].map((run) =>
        run().then(
          () => "no error was raised",
          (error: BrasilInterfaceApiError) => `${error.kind} ${error.message}`,
        ),
      ),
    );
    expect(messages).toEqual(
      ["listSince", "getByNsu", "getByKey"].map((name, i) => {
        const text = `receivedInvoice.${name}: cStat 656: too many queries, wait one hour`;
        return `rate_limited ${text}${i === 0 ? shown : ""}`;
      }),
    );
  });

  const limited = answer("656", [zip(SUMMARY)]);
  it.each(["ultNSU", "maxNSU", "loteDistDFeInt"])(
    "raises rate_limited for a 656 with %s absent or twice",
    async (name) => {
      for (const by of ["", "$&$&"]) {
        server.reply = { body: withElement(limited, name, by) };
        for (const run of [list, byNsu, byKey]) {
          const got = await failure(() => run());
          expect(got).toEqual(["rate_limited", "receivedInvoice.R6", null]);
        }
      }
    },
  );

  it.each(AROUND)("raises upstream for a 656 with %s twice", async (name) => {
    server.reply = { body: withElement(limited, name, "$&$&") };
    expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
  });

  it("raises rate_limited for HTTP 429, with one request", async () => {
    server.reply = { status: 429, headers: { "retry-after": "60" }, body: answer("137") };
    expect(await failure(() => list())).toEqual(["rate_limited", "C-ERR-2", null]);
    expect(server.seen).toHaveLength(1);
  });

  it.each([
    ..."280 281 283 284 285 286 472 473 593".split(" ").map((code) => [code, "auth", null]),
    ["489", "invalid_input", "taxId"],
    ["490", "invalid_input", "taxId"],
    ..."108 109 214 215 252 279 287 488 491 613 620 655 999"
      .split(" ")
      .map((code) => [code, "upstream", null]),
  ])("raises for %s", async (code, kind, field) => {
    server.reply = { body: answer(code as string) };
    for (const run of [list, byNsu, byKey]) {
      expect(await failure(() => run())).toEqual([kind, "receivedInvoice.R6", field]);
    }
  });

  it("names the argument a code is about, or raises upstream when there is none", async () => {
    const other = ["upstream", "receivedInvoice.R6", null];
    server.reply = { body: answer("589") };
    expect(await failure(() => list())).toEqual(refused("afterNsu"));
    expect(await failure(byNsu)).toEqual(refused("nsu"));
    expect(await failure(byKey)).toEqual(other);
    for (const code of "236 614 615 616 617 618 619 632 640 641 653 654".split(" ")) {
      server.reply = { body: answer(code) };
      expect(await failure(() => list())).toEqual(other);
      expect(await failure(byNsu)).toEqual(other);
      expect(await failure(byKey)).toEqual(refused("key"));
    }
  });

  it.each([201, 204, 302, 307, 401, 403, 404, 500, 503])(
    "raises for HTTP %i, with one request",
    async (status) => {
      const headers = { location: server.baseUrl };
      server.reply = { status, headers, body: status === 204 ? "" : answer("137") };
      expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
      expect(server.seen).toHaveLength(1);
    },
  );

  const good = answer("138", [zip(SUMMARY)]);
  it.each([
    ["nothing", ""],
    ["no XML", "Service Unavailable"],
    ["a DOCTYPE", good.replace("?>", '?><!DOCTYPE x [<!ENTITY e "138">]>')],
    ["a DOCTYPE with an address", good.replace("?>", '?><!DOCTYPE x SYSTEM "file:///etc/passwd">')],
    ["another namespace", soap("<cStat>137</cStat>", "urn:another")],
    ["another envelope", good.replaceAll("schemas.xmlsoap.org", "another.example")],
    ["another root", good.replaceAll("soap:Envelope", "soap:Other")],
    ["a root of no namespace", good.replaceAll("soap:Envelope", "Envelope")],
    ["another response", good.replaceAll(WSDL, "urn:another")],
    ["no status", soap("")],
    ["a status of letters", answer("abc")],
    ["138 with no document", answer("138")],
    ["51 documents", answer("138", Array(51).fill(zip(SUMMARY)))],
    ["no position", soap("<cStat>137</cStat>")],
    ["no last position", soap("<cStat>137</cStat><maxNSU>7</maxNSU>")],
    ["138 with no last position", good.replace(LAST, "")],
    ["138 with no top position", good.replace(MAX, "")],
    [
      "an element in the status",
      soap("<cStat>137<x/></cStat><ultNSU>7</ultNSU><maxNSU>7</maxNSU>"),
    ],
    ["137 with two batches", answer("137", [`${zip(SUMMARY)}</loteDistDFeInt><loteDistDFeInt>`])],
    ["a bad position", answer("137", [], { max: "1e3" })],
  ])("refuses a reply with %s", async (_, body) => {
    server.reply = { body };
    expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
  });

  const once = [...AROUND, "ultNSU", "maxNSU", "loteDistDFeInt"];
  it.each(once)("refuses a reply with %s twice", async (name) => {
    server.reply = { body: withElement(good, name, "$&$&") };
    for (const run of [list, byNsu, byKey]) {
      expect(await failure(() => run())).toEqual(["upstream", "receivedInvoice.R6", null]);
    }
  });

  it("reads CDATA, and skips comments", async () => {
    const body = good.replace("<cStat>138<", "<cStat>1<!-- 9 --><![CDATA[3]]>8<");
    server.reply = { body };
    expect(await list()).toMatchObject({ documents: [{ key: KEY }] });
  });

  it("refuses two documents for one NSU", async () => {
    server.reply = { body: answer("138", [zip(SUMMARY), zip(SUMMARY)]) };
    expect(await failure(byNsu)).toEqual(["upstream", "receivedInvoice.R6", null]);
  });

  it("refuses a reply over 16 MiB", async () => {
    server.reply = { body: Buffer.alloc(16 * 1024 * 1024 + 1, " ") };
    expect(await failure(() => list())).toEqual(["upstream", "C-ERR-2", null]);
  });

  it("stops at the time limit", async () => {
    server.reply = { silent: true };
    expect(await failure(() => list({}, { timeout: 200 }))).toEqual(["timeout", "C-ERR-2", null]);
    expect(server.seen.length).toBeLessThanOrEqual(1);
  });
});
