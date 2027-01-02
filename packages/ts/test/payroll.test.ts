import { describe, expect, it } from "vitest";
import { BrasilInterfaceError, payroll } from "../src/index.js";
import { thrown } from "./helpers.js";

/** Every message starts with the function and says something. */
const IRPF_MESSAGE = /^payroll\.calculateIrpf: ./u;
const MESSAGE = /^payroll\.\w+: ./u;

const INPUT = { grossSalary: "5000.00", month: "2026-06" };
const BY_MONTH: readonly [string, (fields: never) => unknown][] = [
  ["calculateInss", payroll.calculateInss],
  ["calculateIrpf", payroll.calculateIrpf],
  ["calculateSalary", payroll.calculateSalary],
];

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

  it("reads one decimal place as tenths", () => {
    expect(payroll.calculateFgts({ grossSalary: "5000.5" }).deposit).toBe("400.04");
    expect(payroll.calculateFgts({ grossSalary: "5000.05" }).deposit).toBe("400.00");
  });

  it("taxes a base in the second IRPF bracket before the reduction", () => {
    expect(payroll.calculateIrpf({ ...INPUT, grossSalary: "3300.00" })).toMatchObject({
      taxableBase: "2692.80",
      taxBeforeReduction: "19.80",
      reduction: "19.80",
      tax: "0.00",
      usedSimplified: true,
    });
  });

  it.each(BY_MONTH)("%s takes only the months of an official table", (name, calculate) => {
    for (const month of ["2026-01", "2026-12"]) {
      expect(() => calculate({ ...INPUT, month } as never)).not.toThrow();
    }
    for (const month of ["2025-12", "2027-01"]) {
      expect(thrown(() => calculate({ ...INPUT, month } as never))).toMatchObject({
        kind: "out_of_range",
        function: `payroll.${name}`,
        rule: "payroll.R3",
        field: null,
      });
    }
  });

  it("needs an official IRPF table also when the INSS is given", () => {
    for (const month of ["2025-12", "2027-01"]) {
      expect(
        thrown(() => payroll.calculateIrpf({ ...INPUT, month, inss: "500.00" })),
      ).toMatchObject({
        kind: "out_of_range",
        function: "payroll.calculateIrpf",
        message: expect.stringMatching(IRPF_MESSAGE),
        rule: "payroll.R3",
      });
    }
  });

  it.each(BY_MONTH)("%s refuses a month not written YYYY-MM", (name, calculate) => {
    for (const month of ["2026-00", "2026-13", "2026-6", "2026-06-01", "x2026-06", ["2026-06"]]) {
      expect(thrown(() => calculate({ ...INPUT, month } as never))).toMatchObject({
        kind: "invalid_argument",
        function: `payroll.${name}`,
        rule: "payroll.R2",
        field: "month",
      });
    }
  });

  it.each([...BY_MONTH, ["calculateFgts", payroll.calculateFgts] as const])(
    "%s names the wrong record, field and amount",
    (name, calculate) => {
      const { month: _month, ...fgts } = INPUT;
      const input = name === "calculateFgts" ? fgts : INPUT;
      const amounts = ["", "-1", "1.", "1.234", "01", "1,00", "1.00x", "1".repeat(16), 5, ["5"]];
      for (const [fields, field, rule] of [
        [null, "fields", "payroll.R1"],
        [[], "fields", "payroll.R1"],
        [{ ...input, salary: "1" }, "salary", "C-OPT-1"],
        ...amounts.map((v) => [{ ...input, grossSalary: v }, "grossSalary", "payroll.R1"]),
      ]) {
        expect(thrown(() => calculate(fields as never))).toMatchObject({
          kind: "invalid_argument",
          function: `payroll.${name}`,
          message: expect.stringMatching(MESSAGE),
          rule,
          field,
        });
      }
    },
  );

  it.each([
    ["inss", "1.234", "payroll.R1"],
    ["alimony", "1.234", "payroll.R1"],
    ["otherDeductions", "1.234", "payroll.R1"],
    ["dependents", -1, "payroll.R5"],
    ["dependents", 1.5, "payroll.R5"],
    ["dependents", "2", "payroll.R5"],
  ])("calculateIrpf refuses %s = %s", (field, value, rule) => {
    expect(
      thrown(() => payroll.calculateIrpf({ ...INPUT, [field]: value } as never)),
    ).toMatchObject({
      kind: "invalid_argument",
      function: "payroll.calculateIrpf",
      rule,
      field,
    });
  });

  it("names the category field of the function that reads it", () => {
    const bad = "intern" as never;
    expect(thrown(() => payroll.calculateFgts({ grossSalary: "1", category: bad }))).toMatchObject({
      rule: "payroll.R6",
      field: "category",
    });
    expect(thrown(() => payroll.calculateSalary({ ...INPUT, fgtsCategory: bad }))).toMatchObject({
      rule: "payroll.R6",
      field: "fgtsCategory",
    });
  });
});
