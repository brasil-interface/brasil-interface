import { beforeEach, describe, expect, it, vi } from "vitest";
import { listSince } from "../src/domains/receivedInvoice.js";
import { answer, TAX_ID } from "./receivedInvoiceSamples.js";
import { certificatePem, company, failure, serverRoot } from "./receivedInvoiceServer.js";

// Real addresses are named only in this file. `undici` is replaced whole here, so no test can reach a real service,
// not even when the check it tests is broken.
const sent = vi.hoisted(() => ({ urls: [] as string[], connect: [] as unknown[] }));
vi.mock("undici", () => ({
  Agent: vi.fn(function agent({ connect }: { connect: unknown }) {
    sent.connect.push(connect);
    return { destroy: (): Promise<void> => Promise.resolve() };
  }),
  fetch: (url: string): Promise<Response> => {
    sent.urls.push(url);
    return Promise.resolve(new Response(answer("137")));
  },
}));

const base = { certificatePem, privateKeyPem: company.keyPem, taxId: TAX_ID };
const LOCAL = "https://127.0.0.1:8443/";
const serverCaPem = serverRoot.certPem;

beforeEach(() => {
  sent.urls = [];
  sent.connect = [];
});

describe("the address (R1)", () => {
  it("has one for each environment, and checks the server", async () => {
    await listSince(base);
    await listSince({ ...base, environment: "production" }, { baseUrl: null } as never);
    await listSince({ ...base, environment: "test" }, {});
    await listSince(base, { baseUrl: LOCAL, serverCaPem });
    expect(sent.urls).toEqual([
      "https://www1.nfe.fazenda.gov.br/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx",
      "https://www1.nfe.fazenda.gov.br/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx",
      "https://hom1.nfe.fazenda.gov.br/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx",
      "https://127.0.0.1:8443/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx",
    ]);
    expect(sent.connect).toHaveLength(4);
    for (const connect of sent.connect) {
      expect(connect).toMatchObject({ rejectUnauthorized: true });
    }
  });

  it.each([
    "https://127.0.0.1:8443",
    "http://127.0.0.1:8443/",
    "https://127.0.0.1/",
    "https://127.0.0.1:0/",
    "https://127.0.0.1:65536/",
    "https://localhost:8443/",
    "https://127.0.0.1:8443/x/",
    "https://127.0.0.1:8443@evil.example/",
    "https://evil.example/",
    "https://www1.nfe.fazenda.gov.br/",
    "https://hom1.nfe.fazenda.gov.br/",
    "",
  ])("refuses the address %j", async (baseUrl) => {
    const got = await failure(() => listSince(base, { baseUrl, serverCaPem }));
    expect([got[0], got[2]]).toEqual(["invalid_argument", "baseUrl"]);
    expect(sent.urls).toEqual([]);
  });

  it.each([
    ["baseUrl alone", {}, { baseUrl: LOCAL }, "serverCaPem"],
    ["serverCaPem alone", {}, { serverCaPem }, "serverCaPem"],
    ["a bad serverCaPem", {}, { baseUrl: LOCAL, serverCaPem: "not PEM" }, "serverCaPem"],
    ["another environment", { environment: "homologation" }, {}, "environment"],
    ["a null environment", { environment: null }, {}, "environment"],
  ])("refuses %s", async (_, change, options, field) => {
    const got = await failure(() => listSince({ ...base, ...(change as object) }, options));
    expect(got).toEqual(["invalid_argument", "receivedInvoice.R1", field]);
    expect(sent.urls).toEqual([]);
  });

  it("refuses an address that changes between two reads", async () => {
    let reads = 0;
    const changing = {
      serverCaPem,
      get baseUrl(): string {
        reads += 1;
        return reads === 1 ? "https://evil.example/" : LOCAL;
      },
    };
    const got = await failure(() => listSince(base, changing));
    expect(got).toEqual(["invalid_argument", "receivedInvoice.R1", "baseUrl"]);
    expect(sent.urls).toEqual([]);
  });
});
