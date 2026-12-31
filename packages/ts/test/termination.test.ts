import { describe, expect, it } from "vitest";
import { BrasilInterfaceError, termination } from "../src/index.js";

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
});
