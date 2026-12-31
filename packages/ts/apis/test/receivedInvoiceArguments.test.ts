import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { getByKey, getByNsu, listSince } from "../src/domains/receivedInvoice.js";
import { answer, KEY, TAX_ID } from "./receivedInvoiceSamples.js";
import {
  certificatePem,
  company,
  companyMiddle,
  companyRoot,
  FakeServer,
  failure,
  serverRoot,
  stranger,
} from "./receivedInvoiceServer.js";

type Run = (request: object | null, options: object) => Promise<unknown>;

const server = new FakeServer();
const base = { certificatePem, privateKeyPem: company.keyPem, taxId: TAX_ID };
const CALLS = [
  ["listSince", listSince as Run, "afterNsu", "1"],
  ["getByNsu", getByNsu as Run, "nsu", "1"],
  ["getByKey", getByKey as Run, "key", KEY],
] as const;

function options(): object {
  return { baseUrl: server.baseUrl, serverCaPem: serverRoot.certPem };
}

beforeAll(() => server.start());
afterAll(() => server.stop());
beforeEach(() => {
  server.seen = [];
  server.reply = { body: answer("137") };
});

describe("the order of the checks (R3)", () => {
  it.each(CALLS)("is the one of the signature in %s", async (_, run, field, value) => {
    const given: Record<string, unknown> = {
      certificatePem: "bad",
      privateKeyPem: "bad",
      taxId: "bad",
      [field]: "bad",
      environment: "bad",
      stateCode: "bad",
    };
    const fixes = {
      certificatePem,
      // A good key, but of another certificate: this needs two fields, so it comes last (C-SIG-12).
      privateKeyPem: stranger.keyPem,
      taxId: TAX_ID,
      [field]: value,
      environment: "test",
      stateCode: "35",
    };
    const found: unknown[] = [];
    async function next(request: object | null, change: object = {}): Promise<void> {
      found.push((await failure(() => run(request, { ...options(), ...change })))[2]);
    }
    await next(null, { nope: 1 });
    await next({ ...given, afterNSU: "1" }, { nope: 1 });
    await next(null, { timeout: 0 });
    await next({ ...given, afterNSU: "1" }, { baseUrl: "https://evil.example/" });
    await next({ ...given, afterNSU: "1" }, { serverCaPem: "bad" });
    await next(null);
    await next({ ...given, afterNSU: undefined });
    for (const [name, good] of Object.entries(fixes)) {
      await next(given);
      given[name] = good;
    }
    await next(given);
    expect(found).toEqual([
      ...["nope", "nope", "timeout", "baseUrl", "serverCaPem", "request", "afterNSU"],
      ...["certificatePem", "privateKeyPem", "taxId", field, "environment", "stateCode"],
      "privateKeyPem",
    ]);
    expect(server.seen).toEqual([]);
  });

  it.each(CALLS)("refuses a field %s does not have", async (_, run, field, value) => {
    const others = ["afterNsu", "nsu", "key"].filter((name) => name !== field);
    for (const name of [...others, "afterNSU", "toString"]) {
      const got = await failure(() => run({ ...base, [field]: value, [name]: "1" }, options()));
      expect(got).toEqual(["invalid_argument", "receivedInvoice.R3", name]);
    }
    expect(server.seen).toEqual([]);
  });
});

describe("the PEM (R2)", () => {
  /** A block with the lines `openssl pkcs12` writes before it. */
  function bag(name: string, pem: string): string {
    return [
      "Bag Attributes",
      "    localKeyID: 01 00 00 00 ",
      `    friendlyName: ${name} Inven\u00e7\u00e3o`,
      ...(pem.includes("CERTIFICATE")
        ? [`subject=C = BR, CN = ${name}`, "", "issuer=C = BR, CN = Invented", ""]
        : ["Key Attributes", "    X509v3 Key Usage: 10 "]),
      pem,
    ].join("\n");
  }

  it("takes the lines of openssl, and the certificates after the first in any order", async () => {
    const [own, middle, root] = [company, companyMiddle, companyRoot].map(({ name, certPem }) =>
      bag(name, certPem),
    );
    const privateKeyPem = bag(company.name, company.keyPem);
    for (const chain of [
      [own, middle, root],
      [own, root, middle],
    ]) {
      await listSince({ ...base, certificatePem: chain.join(""), privateKeyPem }, options());
    }
    expect(server.seen.map(({ client }) => client)).toEqual([company.name, company.name]);
  });

  it("wants the certificate of the key first", async () => {
    const given = { ...base, certificatePem: companyMiddle.certPem + company.certPem };
    expect(await failure(() => listSince(given, options()))).toEqual([
      "invalid_argument",
      "receivedInvoice.R2",
      "privateKeyPem",
    ]);
    expect(server.seen).toEqual([]);
  });
});
