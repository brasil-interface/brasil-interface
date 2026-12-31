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
      /** A list holds the reasons the rule allows (icpCertificate.R3). */
      failureReason: string | string[] | null;
    };
    error?: { kind: string; rule: string; field?: string };
  };
}

const casesPath = resolve(import.meta.dirname, "../../../../spec/cases/icpCertificate.json");
const doc = JSON.parse(readFileSync(casesPath, "utf8")) as { cases: SharedCase[] };

describe("icpCertificate shared cases", () => {
  for (const tc of doc.cases) {
    it(tc.id, async () => {
      const opts = tc.options ?? {};
      if (tc.expect.error) {
        try {
          await inspect(tc.args[0], opts);
          expect.fail("expected error");
        } catch (err) {
          expect(err).toBeInstanceOf(BrasilInterfaceCryptoError);
          const ce = err as BrasilInterfaceCryptoError;
          expect(ce.kind).toBe(tc.expect.error.kind);
          expect(ce.rule).toBe(tc.expect.error.rule);
          if ("field" in tc.expect.error && tc.expect.error.field) {
            expect(ce.field).toBe(tc.expect.error.field);
          }
        }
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
      expect([want?.failureReason].flat()).toContain(info.failureReason);
    });
  }
});
