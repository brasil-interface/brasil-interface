import { describe, expect, it } from "vitest";
import { cnesType } from "../src/index.js";

describe("cnesType", () => {
  it("accepts valid 1- and 2-digit codes with optional surrounding whitespace", () => {
    expect(cnesType.isValid("01")).toBe(true);
    expect(cnesType.isValid("22")).toBe(true);
    expect(cnesType.isValid("73")).toBe(true);
    expect(cnesType.isValid("85")).toBe(true);
    expect(cnesType.isValid("1")).toBe(true);
    expect(cnesType.isValid("7")).toBe(true);
    expect(cnesType.isValid(" 01 ")).toBe(true);
    expect(cnesType.isValid("\n73\n")).toBe(true);
    expect(cnesType.isValid(" 1 ")).toBe(true);
    expect(cnesType.isValid(`01${" ".repeat(254)}`)).toBe(true);
    expect(cnesType.isValid(`1${" ".repeat(255)}`)).toBe(true);
  });

  it("rejects unknown, malformed, non-ASCII, over-limit and non-string values", () => {
    expect(cnesType.isValid("00")).toBe(false);
    expect(cnesType.isValid("03")).toBe(false);
    expect(cnesType.isValid("99")).toBe(false);
    expect(cnesType.isValid("0")).toBe(false);
    expect(cnesType.isValid("3")).toBe(false);
    expect(cnesType.isValid("9")).toBe(false);
    expect(cnesType.isValid("")).toBe(false);
    expect(cnesType.isValid("   ")).toBe(false);
    expect(cnesType.isValid("001")).toBe(false);
    expect(cnesType.isValid("0 1")).toBe(false);
    expect(cnesType.isValid("1a")).toBe(false);
    expect(cnesType.isValid("01.")).toBe(false);
    expect(cnesType.isValid("０１")).toBe(false);
    expect(cnesType.isValid("٠١")).toBe(false);
    expect(cnesType.isValid(`01${" ".repeat(255)}`)).toBe(false);
    expect(cnesType.isValid(null as unknown as string)).toBe(false);
    expect(cnesType.isValid(1 as unknown as string)).toBe(false);
  });

  it("returns the canonical record for valid codes and null otherwise", () => {
    expect(cnesType.get("01")).toEqual({ code: "01", description: "POSTO DE SAUDE" });
    expect(cnesType.get("1")).toEqual({ code: "01", description: "POSTO DE SAUDE" });
    expect(cnesType.get(" 5 ")).toEqual({ code: "05", description: "HOSPITAL GERAL" });
    expect(cnesType.get("7")).toEqual({ code: "07", description: "HOSPITAL ESPECIALIZADO" });
    expect(cnesType.get("85")).toEqual({ code: "85", description: "CENTRO DE IMUNIZACAO" });
    expect(cnesType.get("00")).toBeNull();
    expect(cnesType.get("03")).toBeNull();
    expect(cnesType.get("3")).toBeNull();
    expect(cnesType.get("")).toBeNull();
    expect(cnesType.get("0 1")).toBeNull();
    expect(cnesType.get("001")).toBeNull();
    expect(cnesType.get("０１")).toBeNull();
    expect(cnesType.get(`01${" ".repeat(255)}`)).toBeNull();
    expect(cnesType.get(null as unknown as string)).toBeNull();
    expect(cnesType.get(1 as unknown as string)).toBeNull();
  });
});

describe("cnesType.list", () => {
  it("lists all 39 facility types in ascending code order", () => {
    const items = cnesType.list();
    expect(items).toHaveLength(39);
    expect(items[0]).toEqual({ code: "01", description: "POSTO DE SAUDE" });
    expect(items.at(-1)).toEqual({ code: "85", description: "CENTRO DE IMUNIZACAO" });
    const codes = items.map((item) => item.code);
    expect(codes).toEqual([...codes].sort((a, b) => Number(a) - Number(b)));
    expect(cnesType.list()).not.toBe(items);
  });
});
