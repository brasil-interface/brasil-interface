import { badArgument } from "../errors.js";
import { isAbsent, isRecord } from "../options.js";

/** Input for {@link calculate}. */
export interface TerminationInput {
  readonly grossSalary: string;
  readonly admissionDate: string;
  readonly terminationDate: string;
  readonly terminationType: string;
  readonly noticeMode: string;
  readonly expiredVacationPeriods?: number | null;
  readonly fgtsBalance?: string | null;
}

/** Itemized result of {@link calculate} (calculation aid only, not legal advice). */
export interface TerminationResult {
  readonly salaryBalance: string;
  readonly noticeDays: number;
  readonly noticePay: string;
  readonly thirteenthProportional: string;
  readonly proportionalVacation: string;
  readonly proportionalVacationThird: string;
  readonly expiredVacation: string;
  readonly expiredVacationThird: string;
  readonly totalGross: string;
  readonly fgtsFine: string;
}

const DECIMAL_RE = /^(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?$/u;
const DATE_RE = /^([0-9]{4})-([0-9]{2})-([0-9]{2})$/u;
const ALLOWED_KEYS = new Set([
  "grossSalary",
  "admissionDate",
  "terminationDate",
  "terminationType",
  "noticeMode",
  "expiredVacationPeriods",
  "fgtsBalance",
]);
const TERMINATION_TYPES = new Set([
  "dismissal_without_cause",
  "dismissal_for_cause",
  "resignation",
  "mutual_agreement",
]);
const NOTICE_MODES = new Set(["worked", "indemnified", "waived"]);

interface Ymd {
  readonly y: number;
  readonly m: number;
  readonly d: number;
}

function isLeap(y: number): boolean {
  return (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
}

function daysInMonth(y: number, m: number): number {
  if (m === 2) {
    return isLeap(y) ? 29 : 28;
  }
  return m === 4 || m === 6 || m === 9 || m === 11 ? 30 : 31;
}

function parseDate(fn: string, field: string, value: unknown): Ymd {
  if (typeof value !== "string") {
    throw badArgument(fn, field, "termination.R1", `${field} must be an ISO date YYYY-MM-DD`);
  }
  const m = DATE_RE.exec(value);
  if (!m) {
    throw badArgument(fn, field, "termination.R1", `${field} must be an ISO date YYYY-MM-DD`);
  }
  const y = Number(m[1]);
  const mo = Number(m[2]);
  const d = Number(m[3]);
  if (y < 1 || mo < 1 || mo > 12 || d < 1 || d > daysInMonth(y, mo)) {
    throw badArgument(fn, field, "termination.R1", `${field} is not a valid calendar date`);
  }
  return { y, m: mo, d };
}

function toEpochDays(dt: Ymd): number {
  return Math.floor(Date.UTC(dt.y, dt.m - 1, dt.d) / 86400000);
}

function fromEpochDays(days: number): Ymd {
  const dt = new Date(days * 86400000);
  return { y: dt.getUTCFullYear(), m: dt.getUTCMonth() + 1, d: dt.getUTCDate() };
}

function addDays(dt: Ymd, n: number): Ymd {
  return fromEpochDays(toEpochDays(dt) + n);
}

function completedYears(adm: Ymd, end: Ymd): number {
  let y = end.y - adm.y;
  if (end.m < adm.m || (end.m === adm.m && end.d < adm.d)) {
    y -= 1;
  }
  return Math.max(y, 0);
}

function addYearsClamped(dt: Ymd, years: number): Ymd {
  const y = dt.y + years;
  const maxD = daysInMonth(y, dt.m);
  return { y, m: dt.m, d: Math.min(dt.d, maxD) };
}

function parseCents(fn: string, field: string, value: unknown): bigint {
  if (typeof value !== "string" || !DECIMAL_RE.test(value)) {
    throw badArgument(
      fn,
      field,
      "termination.R1",
      `${field} must be a non-negative decimal with at most 2 decimal places`,
    );
  }
  const dot = value.indexOf(".");
  if (dot < 0) {
    return BigInt(value) * 100n;
  }
  return BigInt(value.slice(0, dot)) * 100n + BigInt(value.slice(dot + 1).padEnd(2, "0"));
}

function formatCents(cents: bigint): string {
  const intPart = cents / 100n;
  const fracPart = (cents % 100n).toString().padStart(2, "0");
  return `${intPart.toString()}.${fracPart}`;
}

function divHalfUp(num: bigint, den: bigint): bigint {
  return (num + den / 2n) / den;
}

/** Computes itemized CLT termination pay components (calculation aid only, not legal advice). */
export function calculate(fields: TerminationInput): TerminationResult {
  const fn = "termination.calculate";
  if (!isRecord(fields)) {
    throw badArgument(fn, "fields", "termination.R1", "fields must be a record");
  }
  const rec = fields as unknown as Record<string, unknown>;
  for (const key of Object.keys(rec)) {
    if (!ALLOWED_KEYS.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field: ${key}`);
    }
  }

  const gross = parseCents(fn, "grossSalary", rec["grossSalary"]);
  const adm = parseDate(fn, "admissionDate", rec["admissionDate"]);
  const term = parseDate(fn, "terminationDate", rec["terminationDate"]);
  if (toEpochDays(term) < toEpochDays(adm)) {
    throw badArgument(
      fn,
      "terminationDate",
      "termination.R1",
      "terminationDate must be on or after admissionDate",
    );
  }

  const ttype = rec["terminationType"];
  if (typeof ttype !== "string" || !TERMINATION_TYPES.has(ttype)) {
    throw badArgument(fn, "terminationType", "termination.R2", "invalid terminationType");
  }
  const noticeMode = rec["noticeMode"];
  if (typeof noticeMode !== "string" || !NOTICE_MODES.has(noticeMode)) {
    throw badArgument(fn, "noticeMode", "termination.R2", "invalid noticeMode");
  }

  let expVacPeriods = 0n;
  const expRaw = rec["expiredVacationPeriods"];
  if (!isAbsent(expRaw)) {
    if (typeof expRaw !== "number" || !Number.isInteger(expRaw) || expRaw < 0) {
      throw badArgument(
        fn,
        "expiredVacationPeriods",
        "termination.R1",
        "expiredVacationPeriods must be a non-negative integer",
      );
    }
    expVacPeriods = BigInt(expRaw);
  }
  const fgtsRaw = rec["fgtsBalance"];
  const fgtsBalance = isAbsent(fgtsRaw) ? 0n : parseCents(fn, "fgtsBalance", fgtsRaw);

  const lastDay = daysInMonth(term.y, term.m);
  const sameMonth = adm.y === term.y && adm.m === term.m;
  let daysWorked: number;
  if (term.d === lastDay && (!sameMonth || adm.d === 1)) {
    daysWorked = 30;
  } else if (sameMonth) {
    daysWorked = Math.min(term.d - adm.d + 1, 30);
  } else {
    daysWorked = Math.min(term.d, 30);
  }
  const salaryBalance = divHalfUp(gross * BigInt(daysWorked), 30n);

  const yrs = completedYears(adm, term);
  let noticeDays = 0;
  if (ttype === "dismissal_without_cause" || ttype === "mutual_agreement") {
    noticeDays = Math.min(90, 30 + 3 * yrs);
  } else if (ttype === "resignation") {
    noticeDays = 30;
  }

  let noticePay = 0n;
  let effEnd = term;
  if (noticeMode === "indemnified" && ttype === "dismissal_without_cause") {
    noticePay = divHalfUp(gross * BigInt(noticeDays), 30n);
    effEnd = addDays(term, noticeDays);
  } else if (noticeMode === "indemnified" && ttype === "mutual_agreement") {
    noticePay = divHalfUp(gross * BigInt(noticeDays), 60n);
    effEnd = addDays(term, noticeDays);
  }

  let thirteenth = 0n;
  let propVac = 0n;
  if (ttype !== "dismissal_for_cause") {
    const jan1: Ymd = { y: term.y, m: 1, d: 1 };
    const start13 = toEpochDays(adm) > toEpochDays(jan1) ? adm : jan1;
    let avos13 = 0;
    let cy = start13.y;
    let cm = start13.m;
    while (cy < effEnd.y || (cy === effEnd.y && cm <= effEnd.m)) {
      const mStart: Ymd = cy === start13.y && cm === start13.m ? start13 : { y: cy, m: cm, d: 1 };
      const mEnd: Ymd =
        cy === effEnd.y && cm === effEnd.m ? effEnd : { y: cy, m: cm, d: daysInMonth(cy, cm) };
      if (toEpochDays(mEnd) - toEpochDays(mStart) + 1 >= 15) {
        avos13 += 1;
      }
      cm += 1;
      if (cm > 12) {
        cm = 1;
        cy += 1;
      }
    }
    thirteenth = divHalfUp(gross * BigInt(avos13), 12n);

    const extraYears = completedYears(adm, effEnd) - completedYears(adm, term);
    const anniv = addYearsClamped(adm, completedYears(adm, effEnd));
    let months = (effEnd.y - anniv.y) * 12 + (effEnd.m - anniv.m);
    if (effEnd.d < anniv.d) {
      months -= 1;
    }
    const ny = anniv.y + Math.floor((anniv.m - 1 + months) / 12);
    const nm = ((anniv.m - 1 + months) % 12) + 1;
    const nd = Math.min(anniv.d, daysInMonth(ny, nm));
    const remDays = toEpochDays(effEnd) - toEpochDays({ y: ny, m: nm, d: nd }) + 1;
    const avosVac = extraYears * 12 + months + (remDays >= 15 ? 1 : 0);
    propVac = divHalfUp(gross * BigInt(avosVac), 12n);
  }

  const propVacThird = divHalfUp(propVac, 3n);
  const expVac = gross * expVacPeriods;
  const expVacThird = divHalfUp(expVac, 3n);
  const totalGross =
    salaryBalance + noticePay + thirteenth + propVac + propVacThird + expVac + expVacThird;

  let fgtsFine = 0n;
  if (ttype === "dismissal_without_cause") {
    fgtsFine = divHalfUp(fgtsBalance * 40n, 100n);
  } else if (ttype === "mutual_agreement") {
    fgtsFine = divHalfUp(fgtsBalance * 20n, 100n);
  }

  return {
    salaryBalance: formatCents(salaryBalance),
    noticeDays,
    noticePay: formatCents(noticePay),
    thirteenthProportional: formatCents(thirteenth),
    proportionalVacation: formatCents(propVac),
    proportionalVacationThird: formatCents(propVacThird),
    expiredVacation: formatCents(expVac),
    expiredVacationThird: formatCents(expVacThird),
    totalGross: formatCents(totalGross),
    fgtsFine: formatCents(fgtsFine),
  };
}
