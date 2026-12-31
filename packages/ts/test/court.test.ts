import { describe, expect, it } from "vitest";
import { court } from "../src/index.js";

describe("court", () => {
  it("finds a code with the dot, without it, and with separators anywhere", () => {
    for (const value of ["8.26", "826", "8-26", " 8 26 ", "8..26"]) {
      expect(court.isValid(value)).toBe(true);
    }
    expect(court.get("8.26")).toEqual({
      code: "826",
      branch: "8",
      court: "26",
      acronym: "TJSP",
      name: "Tribunal de Justiça de São Paulo",
    });
  });

  it("follows the annex order: 6.25 is Sergipe and 6.26 is São Paulo", () => {
    expect(court.get("6.25")?.acronym).toBe("TRE-SE");
    expect(court.get("6.26")?.acronym).toBe("TRE-SP");
  });

  it("has nothing for a code outside the table or of the wrong shape", () => {
    for (const value of ["4.07", "6.90", "8.28", "9.14", "8/26", "82", "8260", "８２６", ""]) {
      expect(court.isValid(value)).toBe(false);
      expect(court.get(value)).toBeNull();
    }
  });

  it("gives false and null, not a throw, for a value that is not text or is over 256 code points", () => {
    for (const value of [null, 826, `826${" ".repeat(254)}`]) {
      expect(court.isValid(value as string)).toBe(false);
      expect(court.get(value as string)).toBeNull();
    }
    expect(court.isValid(`826${" ".repeat(253)}`)).toBe(true);
  });

  it("lists the 107 codes in ascending order", () => {
    const codes = court.list().map((c) => c.code);
    expect(codes).toHaveLength(107);
    expect(codes).toEqual([...codes].sort((a, b) => a.localeCompare(b)));
  });
});
