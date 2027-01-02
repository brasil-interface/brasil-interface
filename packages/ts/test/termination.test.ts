import { describe, expect, it } from "vitest";
import { BrasilInterfaceError, termination } from "../src/index.js";
import { thrown } from "./helpers.js";

/** Every message starts with the function and says something. */
const MESSAGE = /^termination\.calculate: ./u;

const INPUT = {
  grossSalary: "3000.00",
  admissionDate: "2020-01-15",
  terminationDate: "2026-06-15",
  terminationType: "dismissal_without_cause",
  noticeMode: "worked",
};

describe("termination", () => {
  it("calculates dismissal without cause with indemnified notice", () => {
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-01-15",
        terminationDate: "2026-06-15",
        terminationType: "dismissal_without_cause",
        noticeMode: "indemnified",
        fgtsBalance: "7200.00",
      }),
    ).toEqual({
      salaryBalance: "1500.00",
      noticeDays: 36,
      noticePay: "3600.00",
      thirteenthProportional: "1750.00",
      proportionalVacation: "1500.00",
      proportionalVacationThird: "500.00",
      expiredVacation: "0.00",
      expiredVacationThird: "0.00",
      totalGross: "8850.00",
      fgtsFine: "2880.00",
    });
  });

  it("calculates mutual agreement (CLT art. 484-A)", () => {
    const res = termination.calculate({
      grossSalary: "3000.00",
      admissionDate: "2024-01-15",
      terminationDate: "2026-06-15",
      terminationType: "mutual_agreement",
      noticeMode: "indemnified",
      fgtsBalance: "7200.00",
    });
    expect(res.noticePay).toBe("1800.00");
    expect(res.fgtsFine).toBe("1440.00");
    expect(res.totalGross).toBe("7050.00");
  });

  it("rejects terminationDate before admissionDate", () => {
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2026-06-15",
        terminationDate: "2024-01-15",
        terminationType: "resignation",
        noticeMode: "worked",
      }),
    ).toThrow(BrasilInterfaceError);
  });

  it("covers all termination types, edge dates, and validation errors", () => {
    expect(
      termination.calculate({
        grossSalary: "3000",
        admissionDate: "2024-02-29",
        terminationDate: "2025-02-28",
        terminationType: "resignation",
        noticeMode: "worked",
        expiredVacationPeriods: 1,
      }).expiredVacation,
    ).toBe("3000.00");
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2026-03-10",
        terminationDate: "2026-03-15",
        terminationType: "dismissal_for_cause",
        noticeMode: "waived",
      }).salaryBalance,
    ).toBe("600.00");
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2025-01-01",
        terminationDate: "2025-12-20",
        terminationType: "dismissal_without_cause",
        noticeMode: "indemnified",
      }).thirteenthProportional,
    ).toBe("3250.00");
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-06-20",
        terminationDate: "2026-06-15",
        terminationType: "dismissal_without_cause",
        noticeMode: "worked",
      }).noticeDays,
    ).toBe(33);
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2026-02-01",
        terminationDate: "2026-02-28",
        terminationType: "resignation",
        noticeMode: "worked",
      }).salaryBalance,
    ).toBe("3000.00");
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2026-02-10",
        terminationDate: "2026-02-28",
        terminationType: "resignation",
        noticeMode: "worked",
      }).salaryBalance,
    ).toBe("1900.00");
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2026-03-10",
        terminationDate: "2026-03-15",
        terminationType: "resignation",
        noticeMode: "worked",
      }).thirteenthProportional,
    ).toBe("0.00");
    expect(
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2000-02-29",
        terminationDate: "2026-04-30",
        terminationType: "dismissal_without_cause",
        noticeMode: "worked",
      }).noticeDays,
    ).toBe(90);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: 123 as never,
        terminationDate: "2026-06-15",
        terminationType: "resignation",
        noticeMode: "worked",
      }),
    ).toThrow(BrasilInterfaceError);
    expect(() => termination.calculate(null as never)).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-01-15",
        terminationDate: "2026-06-15",
        terminationType: "resignation",
        noticeMode: "worked",
        extra: 1,
      } as never),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "-1.00",
        admissionDate: "2024-01-15",
        terminationDate: "2026-06-15",
        terminationType: "resignation",
        noticeMode: "worked",
      }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-02-30",
        terminationDate: "2026-06-15",
        terminationType: "resignation",
        noticeMode: "worked",
      }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-01-15",
        terminationDate: "bad",
        terminationType: "resignation",
        noticeMode: "worked",
      }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-01-15",
        terminationDate: "2026-06-15",
        terminationType: "other" as never,
        noticeMode: "worked",
      }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-01-15",
        terminationDate: "2026-06-15",
        terminationType: "resignation",
        noticeMode: "other" as never,
      }),
    ).toThrow(BrasilInterfaceError);
    expect(() =>
      termination.calculate({
        grossSalary: "3000.00",
        admissionDate: "2024-01-15",
        terminationDate: "2026-06-15",
        terminationType: "resignation",
        noticeMode: "worked",
        expiredVacationPeriods: -1,
      }),
    ).toThrow(BrasilInterfaceError);
  });

  it("pays no notice, 13th, proportional vacation or fine on dismissal for cause", () => {
    expect(
      termination.calculate({
        ...INPUT,
        terminationType: "dismissal_for_cause",
        noticeMode: "indemnified",
        expiredVacationPeriods: 0,
        fgtsBalance: "7200.00",
      }),
    ).toEqual({
      salaryBalance: "1500.00",
      noticeDays: 0,
      noticePay: "0.00",
      thirteenthProportional: "0.00",
      proportionalVacation: "0.00",
      proportionalVacationThird: "0.00",
      expiredVacation: "0.00",
      expiredVacationThird: "0.00",
      totalGross: "1500.00",
      fgtsFine: "0.00",
    });
  });

  it("counts only months with 15 days for the 13th, also in the projected next year", () => {
    // 20 to 31 January 2026 has 12 days, and the notice ends on 4 January 2027.
    expect(
      termination.calculate({
        ...INPUT,
        admissionDate: "2026-01-20",
        terminationDate: "2026-12-05",
        noticeMode: "indemnified",
      }).thirteenthProportional,
    ).toBe("2750.00");
  });

  it.each(["dismissal_without_cause", "mutual_agreement"])(
    "pays the notice of a %s only when it is indemnified",
    (terminationType) => {
      for (const noticeMode of ["worked", "waived"]) {
        const fields = { ...INPUT, terminationType, noticeMode };
        expect(termination.calculate(fields)).toMatchObject({ noticeDays: 48, noticePay: "0.00" });
      }
    },
  );

  it("reads one decimal place as tenths", () => {
    expect(termination.calculate({ ...INPUT, fgtsBalance: "7200.5" }).fgtsFine).toBe("2880.20");
  });

  it.each([
    "0000-01-01",
    "2024-00-10",
    "2024-13-10",
    "2024-01-00",
    "2024-01-32",
    "2024-04-31",
    "2023-02-29",
    "2024-1-15",
    "x2024-01-15",
    "2024-01-15T00:00",
    ["2024-01-15"],
    20240115,
    null,
  ])("refuses %s as either date", (value) => {
    for (const field of ["admissionDate", "terminationDate"]) {
      expect(
        thrown(() => termination.calculate({ ...INPUT, [field]: value } as never)),
      ).toMatchObject({
        kind: "invalid_argument",
        function: "termination.calculate",
        message: expect.stringMatching(MESSAGE),
        rule: "termination.R1",
        field,
      });
    }
  });

  it.each(["", "-1", "1.", "1.234", "01", "1,00", "1.00x", "1".repeat(16), 3000, ["3000"]])(
    "refuses %s as either amount",
    (value) => {
      for (const field of ["grossSalary", "fgtsBalance"]) {
        expect(
          thrown(() => termination.calculate({ ...INPUT, [field]: value } as never)),
        ).toMatchObject({
          kind: "invalid_argument",
          message: expect.stringMatching(MESSAGE),
          rule: "termination.R1",
          field,
        });
      }
    },
  );

  it.each<[string, unknown, string, string]>([
    ["a null record", null, "fields", "termination.R1"],
    ["a list", [], "fields", "termination.R1"],
    ["an undeclared field", { ...INPUT, salary: "1" }, "salary", "C-OPT-1"],
    ["an unknown type", { ...INPUT, terminationType: "x" }, "terminationType", "termination.R2"],
    ["a missing type", { ...INPUT, terminationType: null }, "terminationType", "termination.R2"],
    ["an unknown notice", { ...INPUT, noticeMode: "x" }, "noticeMode", "termination.R2"],
    ["a missing notice", { ...INPUT, noticeMode: null }, "noticeMode", "termination.R2"],
    ...[-1, 1.5, "2"].map(
      (value) =>
        [
          `${JSON.stringify(value)} expired periods`,
          { ...INPUT, expiredVacationPeriods: value },
          "expiredVacationPeriods",
          "termination.R1",
        ] as [string, unknown, string, string],
    ),
  ])("names the field and the rule of %s", (_what, fields, field, rule) => {
    expect(thrown(() => termination.calculate(fields as never))).toMatchObject({
      kind: "invalid_argument",
      function: "termination.calculate",
      message: expect.stringMatching(MESSAGE),
      rule,
      field,
    });
  });
});
