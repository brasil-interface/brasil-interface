import { describe, expect, it } from "vitest";
import { nfeCheck } from "../src/index.js";

describe("nfeCheck", () => {
  it("computes expectedTotal per MOC 7.0 W16-10", () => {
    expect(nfeCheck.expectedTotal(10000, 500, 200, 1700)).toBe(11000);
    expect(() => nfeCheck.expectedTotal(-1, 0, 0, 0)).toThrow();
  });

  it("checks access key, issuer, recipient, and totals", () => {
    expect(
      nfeCheck.check(
        "35260747300005000101550010000000011000000013",
        "47.300.005/0001-01",
        "",
        10000,
        500,
        0,
        500,
        10000,
      ),
    ).toEqual([]);
    expect(
      nfeCheck.check(
        "35260747300005000101550010000000011000000013",
        "11.222.333/0001-81",
        "",
        10000,
        0,
        0,
        0,
        10000,
      ),
    ).toEqual(["issuer_key_mismatch"]);
  });

  it("checks item NCM, CFOP, CST/CSOSN, and decimal item total with R$ 0.01 tolerance", () => {
    expect(nfeCheck.checkItem("01012100", "5102", "000", "2.5", "10.00", 2500)).toEqual([]);
    expect(nfeCheck.checkItem("01012100", "5102", "101", "3", "0.3333", 100)).toEqual([]);
    expect(nfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", 2001)).toEqual([]);
    expect(nfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", 1999)).toEqual([]);
    expect(nfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", 2002)).toEqual([
      "item_total_mismatch",
    ]);
    expect(nfeCheck.checkItem("00000000", "9999", "99", "2", "10.00", 2500)).toEqual([
      "invalid_ncm",
      "invalid_cfop",
      "invalid_tax_situation",
      "item_total_mismatch",
    ]);
  });
});
