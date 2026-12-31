import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { SPEC_VERSION } from "../src/index.js";

const IMPORT = /^(?:import|export)\b(?! type\b)(?:[^;"']*\bfrom)?\s*["'](?<name>[^"']+)["']/gmu;
const SCRIPT = /\.js$/u;

/**
 * Every package or Node module that a source file imports at the start, by itself or through the files it imports. A
 * type is no import, and what loads later, with `import()`, is in load.test.ts.
 */
function packagesOf(entry: URL, seen = new Set<string>()): string[] {
  seen.add(entry.href);
  const names = [...readFileSync(entry, "utf8").matchAll(IMPORT)].map(
    (m) => m.groups?.["name"] ?? "",
  );
  return names.flatMap((name) => {
    if (!name.startsWith(".")) {
      return [name];
    }
    const file = new URL(name.replace(SCRIPT, ".ts"), entry);
    return seen.has(file.href) ? [] : packagesOf(file, seen);
  });
}

describe("SPEC_VERSION (C-VER-1)", () => {
  it("is the version of spec/catalog/catalog.json this package implements", () => {
    expect(SPEC_VERSION).toBe("0.1.0");
  });
});

describe("the main entry", () => {
  it("loads no Node module, so it works in a browser", () => {
    expect(packagesOf(new URL("../src/index.ts", import.meta.url))).toEqual(["jose"]);
  });

  it("leaves those to the entry ./received-invoice", () => {
    const { exports } = JSON.parse(
      readFileSync(new URL("../package.json", import.meta.url), "utf8"),
    );
    expect(exports["./received-invoice"]).toEqual({
      types: "./dist/domains/receivedInvoice.d.ts",
      default: "./dist/domains/receivedInvoice.js",
    });
    const found = packagesOf(new URL("../src/domains/receivedInvoice.ts", import.meta.url));
    expect(new Set(found)).toEqual(
      new Set(["@xmldom/xmldom", "node:crypto", "node:tls", "node:zlib", "undici"]),
    );
  });
});
