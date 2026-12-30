import { describe, expect, it } from "vitest";
import { legalDeadline } from "../src/index.js";
import { thrown } from "./helpers.js";

const { getCivilDueDate, getCriminalDueDate, getUrgentCriminalDueDate, getAdministrativeDueDate } =
  legalDeadline;
const ALL = [
  getCivilDueDate,
  getCriminalDueDate,
  getUrgentCriminalDueDate,
  getAdministrativeDueDate,
] as const;

describe("legalDeadline", () => {
  it("counts court business days in a civil deadline", () => {
    expect(getCivilDueDate("2026-03-02", 15, [])).toBe("2026-03-23");
    expect(getCivilDueDate("2026-03-02", 15, ["2026-03-19", "2026-03-19"])).toBe("2026-03-24");
    expect(getCivilDueDate("2026-07-08", 1, [], { uf: "SP" })).toBe("2026-07-10");
  });

  it("suspends the count from 20 December to 20 January", () => {
    expect(getCivilDueDate("2025-12-19", 5, [])).toBe("2026-01-27");
    expect(getCriminalDueDate("2025-12-17", 5, [])).toBe("2026-01-23");
    expect(getUrgentCriminalDueDate("2025-12-17", 5, [])).toBe("2025-12-22");
  });

  it("adds the holidays of the federal courts", () => {
    // Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
    const federal = { federalCourt: true };
    for (const [date, plain, court] of [
      ["2026-02-13", "2026-02-16", "2026-02-18"],
      ["2026-03-31", "2026-04-01", "2026-04-06"],
      ["2026-08-10", "2026-08-11", "2026-08-12"],
      ["2027-10-29", "2027-11-01", "2027-11-03"],
      ["2026-12-18", "2026-12-21", "2027-01-07"],
    ] as const) {
      expect(getUrgentCriminalDueDate(date, 1, [])).toBe(plain);
      expect(getUrgentCriminalDueDate(date, 1, [], federal)).toBe(court);
    }
  });

  it("moves a criminal or administrative due day that is not a business day", () => {
    expect(getCriminalDueDate("2026-03-05", 3, [])).toBe("2026-03-09");
    expect(getAdministrativeDueDate("2026-04-11", 10, [])).toBe("2026-04-22");
    expect(getAdministrativeDueDate("2026-03-02", 10, ["2026-03-12"])).toBe("2026-03-13");
  });

  it("checks the options, days, closedDays and date, in that order", () => {
    for (const fn of ALL) {
      const call = fn as (...args: unknown[]) => string;
      expect(thrown(() => call("x", 0, null, { uf: "XX" }))).toMatchObject({ rule: "C-NORM-9" });
      expect(thrown(() => call("x", 0, null, { other: 1 }))).toMatchObject({ rule: "C-OPT-1" });
      expect(thrown(() => call("x", 1, [], { uf: "ES" }))).toMatchObject({ kind: "unsupported" });
      for (const days of [0, 1.5, "3"]) {
        expect(thrown(() => call("x", days, null))).toMatchObject({ rule: "legalDeadline.R2" });
      }
      // A hole in a list is no date.
      for (const closed of [null, "2026-03-02", ["2026-02-30"], [1], Array(1)]) {
        expect(thrown(() => call("x", 1, closed))).toMatchObject({ rule: "legalDeadline.R3" });
      }
      expect(thrown(() => call("2026-02-30", 1, []))).toMatchObject({ rule: "legalDeadline.R1" });
    }
  });

  it("refuses a due day after 9999-12-31, at once for a huge count", () => {
    for (const fn of ALL) {
      for (const days of [1, 1e300]) {
        expect(thrown(() => fn("9999-12-31", days, []))).toMatchObject({
          kind: "out_of_range",
          rule: "legalDeadline.R14",
        });
      }
    }
    expect(getAdministrativeDueDate("9999-12-30", 1, [])).toBe("9999-12-31");
  });
});
