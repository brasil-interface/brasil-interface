import { beforeEach, describe, expect, it, vi } from "vitest";
import { type ListSinceRequest, listSince } from "../src/domains/receivedInvoice.js";
import { addressOptions, cases, requestOf, serverRoot } from "./receivedInvoiceCases.js";
import { failure, outcome } from "./receivedInvoiceServer.js";

// Real addresses are named only in this file. `undici` is replaced whole here, so no test can reach a real service,
// not even when the check it tests is broken.
const sent = vi.hoisted(() => ({
  urls: [] as string[],
  connect: [] as unknown[],
  closed: 0,
  down: false,
}));
vi.mock("undici", () => ({
  Agent: vi.fn(function agent({ connect }: { connect: unknown }) {
    sent.connect.push(connect);
    return {
      destroy: (): Promise<void> => {
        sent.closed += 1;
        return Promise.resolve();
      },
    };
  }),
  fetch: (url: string): Promise<Response> => {
    sent.urls.push(url);
    return sent.down
      ? Promise.reject(new Error("down"))
      : Promise.resolve(new Response(cases.texts["empty"]));
  },
}));

const base = requestOf("listSince") as unknown as ListSinceRequest;
const LOCAL = "https://127.0.0.1:8443/";
const serverCaPem = serverRoot.certPem;

beforeEach(() => {
  sent.urls = [];
  sent.connect = [];
  sent.closed = 0;
  sent.down = false;
});

describe("the address (R1)", () => {
  it.each(cases.addresses)("$id", async ({ request, options, expect: { error, url } }) => {
    const got = await outcome(
      () => listSince(requestOf("listSince", request) as never, addressOptions(options)),
      error,
    );
    expect(got).toMatchObject(error === undefined ? { returns: { documents: [] } } : { error });
    expect(sent.urls).toEqual(url === undefined ? [] : [url]);
    expect(sent.connect).toMatchObject(sent.urls.map(() => ({ rejectUnauthorized: true })));
  });

  /** Gives the first value on the first read, and the second one after that. */
  function changing(name: string, first: unknown, then: unknown): object {
    let reads = 0;
    return Object.defineProperty({}, name, {
      enumerable: true,
      get: (): unknown => {
        reads += 1;
        return reads === 1 ? first : then;
      },
    });
  }

  it("uses the address it checked when a getter changes it", async () => {
    const good = Object.assign(changing("baseUrl", LOCAL, "https://evil.example/"), {
      serverCaPem,
    });
    await listSince(base, good);
    expect(sent.urls).toEqual([`${LOCAL}NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx`]);
    const bad = Object.assign(changing("baseUrl", "https://evil.example/", LOCAL), { serverCaPem });
    expect(await failure(() => listSince(base, bad))).toEqual([
      "invalid_argument",
      "receivedInvoice.R1",
      "baseUrl",
    ]);
    expect(sent.urls).toHaveLength(1);
  });

  it("uses the root it checked when a getter changes it", async () => {
    const good = Object.assign(changing("serverCaPem", serverCaPem, "not PEM"), { baseUrl: LOCAL });
    await listSince(base, good);
    const gone = Object.assign(changing("serverCaPem", undefined, serverCaPem), { baseUrl: LOCAL });
    expect(await failure(() => listSince(base, gone))).toEqual([
      "invalid_argument",
      "receivedInvoice.R1",
      "serverCaPem",
    ]);
    expect(sent.urls).toHaveLength(1);
  });

  it("uses the environment it checked when a getter changes it", async () => {
    await listSince(Object.assign(changing("environment", "test", "production"), base));
    expect(sent.urls).toEqual([
      "https://hom1.nfe.fazenda.gov.br/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx",
    ]);
  });

  it("refuses an address that is not a string, from a getter too", async () => {
    const address = {
      toString: (): string => LOCAL,
      replace: (): string => "https://evil.example",
      slice: (): string => "https://evil.example",
    };
    for (const options of [{ baseUrl: address }, changing("baseUrl", address, LOCAL)]) {
      const given = Object.defineProperty(options, "serverCaPem", { value: serverCaPem });
      expect(await failure(() => listSince(base, given as never))).toEqual([
        "invalid_argument",
        "C-OPT-2",
        "baseUrl",
      ]);
    }
    expect(sent.urls).toEqual([]);
  });

  it("closes the connection after each call, good or bad", async () => {
    await listSince(base);
    expect(sent.closed).toBe(1);
    sent.down = true;
    expect(await failure(() => listSince(base))).toEqual(["network", "C-ERR-2", null]);
    expect(sent.closed).toBe(2);
  });
});
