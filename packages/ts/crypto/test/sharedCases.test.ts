import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { BrasilInterfaceCryptoError, inspect } from "../src/icpCertificate.js";

interface SharedCase {
  id: string;
  args: [string];
  options?: {
    intermediatesPem?: string[];
    rootsPem?: string[];
    now?: string;
    purpose?: "any" | "signing" | "clientAuth";
  };
  expect: {
    returns?: {
      kind: string;
      cpf: string | null;
      cnpj: string | null;
      chainValid: boolean;
      revocation: string;
      status: string;
      failureReason: string | null;
    };
    error?: { kind: string; rule: string };
  };
}

const casesPath = resolve(import.meta.dirname, "../../../../spec/cases/icpCertificate.json");
const doc = JSON.parse(readFileSync(casesPath, "utf8")) as { cases: SharedCase[] };

describe("icpCertificate shared cases", () => {
  for (const tc of doc.cases) {
    it(tc.id, async () => {
      const opts = tc.options ?? {};
      if (tc.expect.error) {
        await expect(inspect(tc.args[0], opts)).rejects.toThrow(BrasilInterfaceCryptoError);
        return;
      }
      const info = await inspect(tc.args[0], opts);
      const want = tc.expect.returns;
      expect(want).toBeDefined();
      expect(info.kind).toBe(want?.kind);
      expect(info.cpf).toBe(want?.cpf);
      expect(info.cnpj).toBe(want?.cnpj);
      expect(info.chainValid).toBe(want?.chainValid);
      expect(info.revocation).toBe(want?.revocation);
      expect(info.status).toBe(want?.status);
      expect(info.failureReason).toBe(want?.failureReason);
    });
  }
});
