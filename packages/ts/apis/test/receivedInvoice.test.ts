import { Buffer } from "node:buffer";
import { mkdtempSync, readdirSync, rmSync } from "node:fs";
import type { ServerResponse } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import process from "node:process";
import tls from "node:tls";
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { issue } from "./certificates.js";
import { company, FUNCTIONS, optionsOf, replyOf, requestOf } from "./receivedInvoiceCases.js";
import { FakeServer, failure } from "./receivedInvoiceServer.js";

// Only what other languages cannot have. The cases for all of them are in receivedInvoiceCases.test.ts.
const FNS = ["listSince", "getByNsu", "getByKey"] as const;
const server = new FakeServer();

function list(change: object = {}, optionChange: object = {}): Promise<unknown> {
  const request = { ...requestOf("listSince"), ...change };
  return FUNCTIONS.listSince(request, { ...optionsOf(server.baseUrl), ...optionChange });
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

beforeAll(() => server.start());
afterAll(() => server.stop());
afterEach(() => vi.unstubAllEnvs());
beforeEach(() => {
  server.seen = [];
  server.reply = replyOf({ text: "empty" });
});

describe("the request (R2, R3)", () => {
  it.each([undefined, "text", 1, []])("refuses the request %j", async (request) => {
    for (const fn of FNS) {
      const got = await failure(() => FUNCTIONS[fn](request, optionsOf(server.baseUrl)));
      expect(got).toEqual(["invalid_argument", "receivedInvoice.R3", "request"]);
    }
    expect(server.seen).toEqual([]);
  });

  it("refuses a field with the name of a method of every object", async () => {
    for (const fn of FNS) {
      const request = { ...requestOf(fn), toString: "1" };
      const got = await failure(() => FUNCTIONS[fn](request, optionsOf(server.baseUrl)));
      expect(got).toEqual(["invalid_argument", "receivedInvoice.R3", "toString"]);
    }
  });

  it("reads each field once", async () => {
    const given = { ...optionsOf(server.baseUrl), timeout: 5000, userAgent: "x" };
    const own = { listSince: { afterNsu: "1" }, getByNsu: {}, getByKey: {} };
    for (const fn of FNS) {
      const fields = { ...requestOf(fn, own[fn]), environment: "test", stateCode: "35" };
      const reads = new Map<string, number>();
      await FUNCTIONS[fn](watched(fields, reads), watched(given, reads));
      const names = [...Object.keys(fields), ...Object.keys(given)];
      expect(reads).toEqual(new Map(names.map((name) => [name, 1])));
    }
  });

  // Node.js itself takes both.
  it.each([
    ["certificatePem", Buffer.from(company.certPem)],
    ["privateKeyPem", company.key],
  ])("refuses a %s that is not text", async (field, value) => {
    expect(await failure(() => list({ [field]: value }))).toEqual([
      "invalid_argument",
      "receivedInvoice.R2",
      field,
    ]);
    expect(server.seen).toEqual([]);
  });
});

describe("the options (R1)", () => {
  it("refuses an option it does not have", async () => {
    const got = await failure(() => list({}, { rejectUnauthorized: false }));
    expect(got).toEqual(["invalid_argument", "C-OPT-1", "rejectUnauthorized"]);
  });

  it("always checks the certificate of the server", async () => {
    vi.stubEnv("NODE_TLS_REJECT_UNAUTHORIZED", "0");
    const serverCaPem = issue("Another Server Root", "ca").certPem;
    expect(await failure(() => list({}, { serverCaPem }))).toEqual(["network", "C-ERR-2", null]);
    expect(server.seen).toEqual([]);
  });

  it("checks the host name of the server", async () => {
    const other = new FakeServer("127.0.0.2");
    await other.start();
    const got = await failure(() => list({}, { baseUrl: other.baseUrl }));
    other.stop();
    expect(got).toEqual(["network", "C-ERR-2", null]);
    expect(other.seen).toEqual([]);
  });

  it("takes no TLS before 1.2, whatever the machine allows", async () => {
    const old = {
      minVersion: "TLSv1.1",
      maxVersion: "TLSv1.1",
      ciphers: "ALL:@SECLEVEL=0",
    } as const;
    const other = new FakeServer("127.0.0.1", old);
    await other.start();
    const { DEFAULT_MIN_VERSION: version, DEFAULT_CIPHERS: ciphers } = tls;
    Object.assign(tls, { DEFAULT_MIN_VERSION: "TLSv1.1", DEFAULT_CIPHERS: "ALL:@SECLEVEL=0" });
    const got = await failure(() => list({}, { baseUrl: other.baseUrl }));
    Object.assign(tls, { DEFAULT_MIN_VERSION: version, DEFAULT_CIPHERS: ciphers });
    other.stop();
    expect(got).toEqual(["network", "C-ERR-2", null]);
    expect(other.seen).toEqual([]);
  });

  it("uses no proxy", async () => {
    for (const name of ["HTTPS_PROXY", "HTTP_PROXY", "ALL_PROXY"]) {
      vi.stubEnv(name, "http://127.0.0.1:1");
      vi.stubEnv(name.toLowerCase(), "http://127.0.0.1:1");
    }
    await list();
    expect(server.seen).toHaveLength(1);
  });
});

describe("the wire (R4)", () => {
  /** Writes a space each 20 ms, after the head. */
  function slowly(res: ServerResponse): void {
    res.writeHead(200);
    const timer = setInterval(() => res.write(" "), 20);
    res.on("close", () => clearInterval(timer));
  }

  it.each([
    ["says nothing", () => undefined],
    ["sends a byte now and then", slowly],
  ])("stops at the time limit a server that %s", async (_, stream) => {
    server.reply = { stream };
    const start = performance.now();
    expect(await failure(() => list({}, { timeout: 500 }))).toEqual(["timeout", "C-ERR-2", null]);
    expect(performance.now() - start).toBeLessThan(5000);
    expect(server.seen).toHaveLength(1);
  });

  it("stops at 16 MiB of a reply with no end", async () => {
    const part = Buffer.alloc(1024 * 1024, " ");
    let sent = 0;
    function endless(res: ServerResponse): void {
      function next(error?: Error | null): void {
        // 64 MiB is an end, for a client that does not stop.
        if (sent === 64) {
          res.end();
        } else if (!error) {
          sent += 1;
          res.write(part, next);
        }
      }
      res.on("error", () => undefined);
      next();
    }
    server.reply = { stream: endless };
    expect(await failure(() => list())).toEqual(["upstream", "C-ERR-2", null]);
    // What the sockets hold comes on top of the 16.
    expect(sent).toBeLessThan(32);
    expect(server.seen).toHaveLength(1);
  });

  it("does not ask again after a closed connection", async () => {
    server.reply = { stream: (res) => res.destroy() };
    expect(await failure(() => list())).toEqual(["network", "C-ERR-2", null]);
    expect(server.seen).toHaveLength(1);
  });
});

it("writes no file and no log (R10)", async () => {
  const folder = mkdtempSync(join(tmpdir(), "received-invoice-"));
  vi.stubEnv("TMPDIR", folder);
  vi.stubEnv("SSLKEYLOGFILE", join(folder, "keys"));
  const outputs = [process.stdout, process.stderr].map((each) => vi.spyOn(each, "write"));
  await list();
  const written = outputs.flatMap((each) => each.mock.calls);
  vi.restoreAllMocks();
  const files = readdirSync(folder);
  rmSync(folder, { recursive: true });
  expect([written, files]).toEqual([[], []]);
  expect(server.seen).toHaveLength(1);
});

describe("a reply made to block the program", () => {
  it("reads an NSU with a long run of spaces inside", async () => {
    const nsu = `<ultNSU>1${" ".repeat(100_000)}1</ultNSU>`;
    server.reply = replyOf({
      text: "empty",
      replace: [["<ultNSU>000000000000007</ultNSU>", nsu]],
    });
    const start = performance.now();
    expect(await failure(() => list())).toEqual(["upstream", "receivedInvoice.R6", null]);
    expect(performance.now() - start).toBeLessThan(1000);
  });

  it("gives the page when one document is very large", async () => {
    const documents = [{ content: "A".repeat(8_000_000) }, { text: "invoice" }];
    server.reply = replyOf({ text: "page", documents });
    expect(await list()).toMatchObject({
      documents: [{ type: "unreadable" }, { type: "invoice" }],
    });
  });
});

it("words the wait of a 656 with the position", async () => {
  server.reply = replyOf({ text: "empty", replace: [["<cStat>137<", "<cStat>656<"]] });
  await expect(list()).rejects.toThrow(
    "receivedInvoice.listSince: cStat 656: too many queries, wait one hour; the last NSU is 000000000000007",
  );
});
