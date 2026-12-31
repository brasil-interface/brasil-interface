// Only a request with a secret loads secretRequest.ts, and with it the Node modules, so that the other clients can be
// bundled for a runtime with none. The built files are what a program gets, so they are built here and run.
import { execFileSync } from "node:child_process";
import { copyFileSync, mkdtempSync, readFileSync, rmSync, symlinkSync } from "node:fs";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";
import { afterAll, afterEach, beforeAll, describe, expect, it, vi } from "vitest";
import { type Client, clientOf } from "../src/http.js";

const apis = fileURLToPath(new URL("../", import.meta.url));
const manifest = JSON.parse(readFileSync(join(apis, "package.json"), "utf8"));
// The received invoices are for Node.js only, and no other entry has them.
const NODE_ONLY = ["./package.json", "./received-invoice"];
const entries = Object.keys(manifest.exports).filter((entry) => !NODE_ONLY.includes(entry));
let folder = "";

function run(entry: string, runtime: string): unknown {
  const name = entry.replace(".", manifest.name);
  const program = join(folder, "loadProgram.mjs");
  return JSON.parse(execFileSync(process.execPath, [program, name, runtime], { encoding: "utf8" }));
}

beforeAll(() => {
  folder = mkdtempSync(join(tmpdir(), "apis-"));
  const typescript = dirname(createRequire(import.meta.url).resolve("typescript/package.json"));
  const options = ["-p", join(apis, "tsconfig.build.json"), "--outDir", join(folder, "dist")];
  execFileSync(process.execPath, [join(typescript, "bin/tsc"), ...options]);
  copyFileSync(join(apis, "package.json"), join(folder, "package.json"));
  copyFileSync(join(apis, "test/loadProgram.mjs"), join(folder, "loadProgram.mjs"));
  symlinkSync(dirname(typescript), join(folder, "node_modules"));
}, 60_000);

afterAll(() => {
  rmSync(folder, { recursive: true });
});

describe("the built package", () => {
  it.each(entries)("loads no Node module for %s and a call of another client", (entry) => {
    expect(run(entry, "node")).toMatchObject({
      imported: [],
      other: { loaded: [], requests: 1 },
    });
  });

  it("loads them for the login", () => {
    expect(run(".", "node")).toMatchObject({
      login: { loaded: expect.arrayContaining(["./secretRequest.js", "node:https"]), requests: 1 },
    });
  });

  it("refuses the login where there are none, and sends nothing", () => {
    expect(run(".", "none")).toMatchObject({
      other: { loaded: [], requests: 1 },
      login: { requests: 0, kind: "network", message: expect.stringContaining("needs Node.js") },
    });
  });
});

describe("the load of secretRequest", () => {
  const client: Client = clientOf("f", "http://127.0.0.1:1", { timeout: 100 });
  const send = vi.fn();
  afterEach(() => {
    vi.doUnmock("../src/secretRequest.js");
    vi.unstubAllGlobals();
    vi.resetModules();
  });

  it.each([
    ["timeout", () => new Promise((resolve) => setTimeout(resolve, 400, { sendSecret: send }))],
    ["network", () => Promise.reject(new Error("no module"))],
  ])("raises %s, and sends nothing, when it does not come", async (kind, load) => {
    vi.resetModules();
    vi.doMock("../src/secretRequest.js", load as () => Promise<object>);
    vi.stubGlobal("fetch", send);
    const { request } = await import("../src/http.js");
    await expect(request(client, "/x", { secret: true })).rejects.toMatchObject({ kind });
    expect(send).not.toHaveBeenCalled();
  });
});
