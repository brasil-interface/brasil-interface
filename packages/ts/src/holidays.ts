/** The holiday rows and the business days that `date` and `legalDeadline` share. */

import { BrasilInterfaceError } from "./errors.js";
import { dateHolidays, type DateHolidaysRow } from "./generated/data.js";
import { dayOf, isoDate, weekday } from "./isoDate.js";
import { isAbsent } from "./options.js";
import { ufOf } from "./uf.js";

/** A row that says a day is a holiday. Only rows that say something else can lack a name. */
export interface HolidayRow extends DateHolidaysRow {
  readonly name: string;
}

/** Easter Sunday of a year, as a day (date.R11: Meeus, Jones and Butcher). */
export function easter(year: number): number {
  const a = year % 19;
  const b = Math.floor(year / 100);
  const c = year % 100;
  const g = Math.floor((b - Math.floor((b + 8) / 25) + 1) / 3);
  const h = (19 * a + b - Math.floor(b / 4) - g + 15) % 30;
  const l = (32 + 2 * (b % 4) + 2 * Math.floor(c / 4) - h - (c % 4)) % 7;
  const m = Math.floor((a + 11 * h + 22 * l) / 451);
  const n = h + l - 7 * m + 114;
  return dayIn(year, Math.floor(n / 31), (n % 31) + 1);
}

export function dayIn(year: number, month: number, day: number): number {
  const [y, m, d] = [String(year).padStart(4, "0"), month, day].map((n) =>
    String(n).padStart(2, "0"),
  );
  return dayOf(`${y}-${m}-${d}`);
}

/** The day a row's rule gives in a year: `MM-DD`, `easter+n`, `easter-n` or `date.R13`. */
function dayOfRule(rule: string, year: number): number {
  if (rule.startsWith("easter")) {
    return easter(year) + Number(rule.slice("easter".length));
  }
  if (rule === "date.R13") {
    // SC, 25 November: a weekday moves to the next Sunday.
    const day = dayIn(year, 11, 25);
    const w = weekday(day);
    return w === 0 || w === 6 ? day : day + 7 - w;
  }
  return dayIn(year, Number(rule.slice(0, 2)), Number(rule.slice(3)));
}

/** The date a row gives in a year, or undefined when its law is not in force on that date (R5). */
export function dateOf(row: HolidayRow, year: number): string | undefined {
  const date = isoDate(dayOfRule(row.rule, year));
  const from = row.validFrom ?? date;
  const until = row.validUntil ?? date;
  return from <= date && date <= until ? date : undefined;
}

/** National rows, plus the UF's when given. A UF with a row on hold is `unsupported` for every date (date.R7). */
export function rowsFor(fn: string, uf: string | undefined, rule = "date.R7"): HolidayRow[] {
  const scope = isAbsent(uf) ? "BR" : ufOf(fn, uf);
  const rows = dateHolidays.filter((row) => row.uf === "BR" || row.uf === scope);
  if (rows.some((row) => row.answer === "unsupported")) {
    throw new BrasilInterfaceError(
      "unsupported",
      fn,
      `${fn}: the holidays of ${scope} are on hold`,
      { rule },
    );
  }
  return rows.filter((row): row is HolidayRow => row.answer === "holiday");
}

/**
 * The business days of one scope (date.R17), less the days that `closed` gives for a year. Each year's holidays are read once per call, not once per day (DEC-261).
 */
export class Calendar {
  private readonly rows: readonly HolidayRow[];
  private readonly years = new Map<number, Set<number>>();

  private readonly closed: (year: number) => readonly number[];

  constructor(rows: readonly HolidayRow[], closed: (year: number) => readonly number[] = () => []) {
    this.rows = rows;
    this.closed = closed;
  }

  /** Monday to Friday, and not a holiday of the scope. */
  business(day: number): boolean {
    const w = weekday(day);
    if (w === 0 || w === 6) {
      return false;
    }
    const year = Number(isoDate(day).slice(0, 4));
    let holidays = this.years.get(year);
    if (holidays === undefined) {
      holidays = new Set(this.closed(year));
      for (const row of this.rows) {
        const date = dateOf(row, year);
        if (date !== undefined) {
          holidays.add(dayOf(date));
        }
      }
      this.years.set(year, holidays);
    }
    return !holidays.has(day);
  }
}
