import { describe, expect, it } from "vitest";
import { BrasilInterfaceError, payroll } from "../src/index.js";

describe("payroll", () => {
  it("calculates progressive INSS for 2026", () => {
    expect(payroll.calculateInss({ grossSalary: "6000.00", month: "2026-06" })).toEqual({
      contribution: "641.50",
      contributionBase: "6000.00",
      ceiling: "8475.55",
      effectiveRate: "10.69",
      act: "Portaria Interministerial MPS/MF nº 13/2026",
    });
  });

  it("rejects 2027-01 without silent fallback", () => {
    expect(() => payroll.calculateInss({ grossSalary: "5000.00", month: "2027-01" })).toThrow(
      BrasilInterfaceError,
    );
  });

  it("calculates IRRF with Lei 15.270/2025 reduction", () => {
    expect(payroll.calculateIrpf({ grossSalary: "5000.00", month: "2026-06" }).tax).toBe("0.00");
    expect(payroll.calculateIrpf({ grossSalary: "6000.00", month: "2026-06" }).tax).toBe("385.11");
  });

  it("calculates FGTS for standard and apprentice", () => {
    expect(payroll.calculateFgts({ grossSalary: "6000.00" }).deposit).toBe("480.00");
    expect(payroll.calculateFgts({ grossSalary: "1621.00", category: "apprentice" }).deposit).toBe(
      "32.42",
    );
  });

  it("calculates full salary breakdown", () => {
    expect(payroll.calculateSalary({ grossSalary: "6000.00", month: "2026-06" })).toEqual({
      grossSalary: "6000.00",
      inss: "641.50",
      irpf: "385.11",
      netSalary: "4973.39",
      fgts: "480.00",
    });
  });

  it("covers edge cases and validation errors", () => {
    expect(payroll.calculateInss({ grossSalary: "0.00", month: "2026-06" }).effectiveRate).toBe(
      "0.00",
    );
    expect(payroll.calculateInss({ grossSalary: "10000", month: "2026-06" }).contribution).toBe(
      "988.07",
    );
    expect(payroll.calculateIrpf({ grossSalary: "0.00", month: "2026-06" }).tax).toBe("0.00");
    expect(
      payroll.calculateIrpf({
        grossSalary: "6000.00",
        month: "2026-06",
        inss: "500.5",
        dependents: 2,
        alimony: "2000.00",
        otherDeductions: "500.00",
      }).tax,
    ).toBe("0.00");
    expect(payroll.calculateIrpf({ grossSalary: "10000.00", month: "2026-06" }).reduction).toBe(
      "0.00",
    );
    expect(() => payroll.calculateInss(null as never)).toThrow(BrasilInterfaceError);
    expect(() =>
      payroll.calculateInss({ grossSalary: "5000.00", month: "2026-06", extra: 1 } as never),
    ).toThrow(BrasilInterfaceError);
    expect(() => payroll.calculateInss({ grossSalary: "-1.00", month: "2026-06" })).toThrow(
      BrasilInterfaceError,
    );
    expect(() => payroll.calculateInss({ grossSalary: "5000.00", month: "2026-13" })).toThrow(
      BrasilInterfaceError,
    );
    expect(() =>
      payroll.calculateIrpf({ grossSalary: "5000.00", month: "2027-01", inss: "500.00" }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      payroll.calculateIrpf({ grossSalary: "5000.00", month: "2026-06", dependents: -1 }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      payroll.calculateFgts({ grossSalary: "5000.00", category: "other" as never }),
    ).toThrow(BrasilInterfaceError);
  });
});
