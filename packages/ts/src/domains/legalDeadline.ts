import { BrasilInterfaceError, badArgument } from "../errors.js";
import { Calendar, dayIn, easter, rowsFor } from "../holidays.js";
import { dayOf, isoDate, parseDay } from "../isoDate.js";
import { flagOf, rejectUndeclared } from "../options.js";

/** Options for {@link getAdministrativeDueDate}. */
export interface GetAdministrativeDueDateOptions {
  /** A UF code, e.g. `"SP"`. Adds that UF's holidays to the national ones. Omit for national holidays only. */
  uf?: string;
}

/** Options for {@link getCivilDueDate}. */
export interface GetCivilDueDateOptions extends GetAdministrativeDueDateOptions {
  /** Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). Default `false`. */
  federalCourt?: boolean;
}

/** Options for {@link getCriminalDueDate}. */
export type GetCriminalDueDateOptions = GetCivilDueDateOptions;

/** Options for {@link getUrgentCriminalDueDate}. */
export type GetUrgentCriminalDueDateOptions = GetCivilDueDateOptions;

const LAST_DAY = dayOf("9999-12-31");

/** The days of a year that close every court (R5) and, with `federal`, the federal and superior courts (R6). */
function courtHolidays(year: number, federal: boolean): number[] {
  const sunday = easter(year);
  const days = [sunday - 47, dayIn(year, 12, 8)];
  if (federal) {
    days.push(sunday - 48, dayIn(year, 8, 11), dayIn(year, 11, 1), dayIn(year, 11, 2));
    days.push(...[4, 3, 2, 1, 0].map((n) => sunday - n));
    days.push(...[1, 2, 3, 4, 5, 6].map((d) => dayIn(year, 1, d)));
    days.push(...Array.from({ length: 12 }, (_, i) => dayIn(year, 12, 20 + i)));
  }
  return days;
}

/** Whether a day is outside 20 December to 20 January (R8). */
function outsideRecess(day: number): boolean {
  const monthDay = isoDate(day).slice(5);
  return monthDay > "01-20" && monthDay < "12-20";
}

/** The start day, the count and the closed days, checked in the order of C-SIG-12. */
function read(fn: string, date: string, days: number, closedDays: readonly string[]) {
  if (!Number.isInteger(days) || days < 1) {
    throw badArgument(fn, "days", "legalDeadline.R2", "days must be a whole number, 1 or more");
  }
  const closed = new Set(
    Array.isArray(closedDays) ? Array.from(closedDays, parseDay) : [undefined],
  );
  if (closed.has(undefined)) {
    throw badArgument(fn, "closedDays", "legalDeadline.R3", "closedDays must be a list of dates");
  }
  const start = parseDay(date);
  if (start === undefined) {
    throw new BrasilInterfaceError("invalid_input", fn, `${fn}: the date is not a real day`, {
      rule: "legalDeadline.R1",
    });
  }
  return { start, closed };
}

/** The n-th day after `from` that counts, or `from` when `n` is 0. */
function nth(fn: string, from: number, n: number, counts: (day: number) => boolean): number {
  let day = from;
  // Each day that counts is at least one day away, so a huge n answers at once.
  for (let left = n; left > 0; ) {
    day += 1;
    if (left > LAST_DAY - day + 1) {
      throw new BrasilInterfaceError("out_of_range", fn, `${fn}: the due day is after 9999-12-31`, {
        rule: "legalDeadline.R14",
      });
    }
    if (counts(day)) {
      left -= 1;
    }
  }
  return day;
}

/**
 * The due day of a deadline in business days, under the CPC and the CLT (legalDeadline.R7). The start day `date` is not counted,
 * and 20 December to 20 January suspends the count. `closedDays` lists the days without court hours that federal and
 * state law do not set: municipal holidays, optional days off, suspensions. Pass `[]` for none.
 * Throws {@link BrasilInterfaceError}: `invalid_input` for a bad date, `invalid_argument` for bad `days`, `closedDays` or
 * options, `unsupported` for a UF whose holidays are on hold, `out_of_range` past 9999-12-31.
 */
export function getCivilDueDate(
  date: string,
  days: number,
  closedDays: readonly string[],
  options?: GetCivilDueDateOptions,
): string {
  const fn = "legalDeadline.getCivilDueDate";
  rejectUndeclared(fn, ["uf", "federalCourt"], options);
  const calendar = courtCalendar(fn, options);
  const { start, closed } = read(fn, date, days, closedDays);
  function open(day: number): boolean {
    return outsideRecess(day) && calendar.business(day) && !closed.has(day);
  }
  return isoDate(nth(fn, start, days, open));
}

/**
 * The due day of a deadline in calendar days, under the CPP (legalDeadline.R10, R11). It starts on the first day with court hours
 * after `date`, and a due day without court hours moves to the next one that has them. 20 December to 20 January suspends
 * the count. `closedDays` and the errors are those of {@link getCivilDueDate}.
 */
export function getCriminalDueDate(
  date: string,
  days: number,
  closedDays: readonly string[],
  options?: GetCriminalDueDateOptions,
): string {
  const fn = "legalDeadline.getCriminalDueDate";
  return criminal(fn, outsideRecess, [date, days, closedDays], options);
}

/**
 * The due day of a criminal deadline that 20 December to 20 January does not suspend: a defendant in custody, Lei Maria da
 * Penha, urgent measures (CPP art. 798-A). All else is as in {@link getCriminalDueDate}.
 */
export function getUrgentCriminalDueDate(
  date: string,
  days: number,
  closedDays: readonly string[],
  options?: GetUrgentCriminalDueDateOptions,
): string {
  const fn = "legalDeadline.getUrgentCriminalDueDate";
  return criminal(fn, () => true, [date, days, closedDays], options);
}

/** A deadline of the CPP, where `counts` tells the days that nothing suspends. */
function criminal(
  fn: string,
  counts: (day: number) => boolean,
  args: [date: string, days: number, closedDays: readonly string[]],
  options: GetCivilDueDateOptions | undefined,
): string {
  rejectUndeclared(fn, ["uf", "federalCourt"], options);
  const calendar = courtCalendar(fn, options);
  const { start, closed } = read(fn, ...args);
  function open(day: number): boolean {
    return counts(day) && calendar.business(day) && !closed.has(day);
  }
  const last = nth(fn, nth(fn, start, 1, open), args[1] - 1, counts);
  return isoDate(nth(fn, last - 1, 1, open));
}

/**
 * The due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative procedure (legalDeadline.R12).
 * Nothing suspends it, and a due day that is not a business day moves to the next one. `closedDays` and the errors are
 * those of {@link getCivilDueDate}.
 */
export function getAdministrativeDueDate(
  date: string,
  days: number,
  closedDays: readonly string[],
  options?: GetAdministrativeDueDateOptions,
): string {
  const fn = "legalDeadline.getAdministrativeDueDate";
  rejectUndeclared(fn, ["uf"], options);
  const calendar = new Calendar(rowsFor(fn, options?.uf, "legalDeadline.R9"));
  const { start, closed } = read(fn, date, days, closedDays);
  const last = nth(fn, start, days, () => true);
  return isoDate(nth(fn, last - 1, 1, (day) => calendar.business(day) && !closed.has(day)));
}

/** The court business days of the options (R5, R6, R9), before `closedDays`. */
function courtCalendar(fn: string, options: GetCivilDueDateOptions | undefined): Calendar {
  const federal = flagOf(fn, "federalCourt", options?.federalCourt);
  const rows = rowsFor(fn, options?.uf, "legalDeadline.R9");
  return new Calendar(rows, (year) => courtHolidays(year, federal));
}
