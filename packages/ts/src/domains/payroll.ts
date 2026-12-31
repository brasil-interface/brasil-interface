import { BrasilInterfaceError, badArgument } from "../errors.js";
import { isAbsent, isRecord } from "../options.js";

/** Input for {@link calculateInss}. */
export interface InssInput {
  readonly grossSalary: string;
  readonly month: string;
}

/** Result of {@link calculateInss}. */
export interface InssResult {
  readonly contribution: string;
  readonly contributionBase: string;
  readonly ceiling: string;
  readonly effectiveRate: string;
  readonly act: string;
}

/** Input for {@link calculateIrpf}. */
export interface IrpfInput {
  readonly grossSalary: string;
  readonly month: string;
  readonly inss?: string | null;
  readonly dependents?: number | null;
  readonly alimony?: string | null;
  readonly otherDeductions?: string | null;
}

/** Result of {@link calculateIrpf}. */
export interface IrpfResult {
  readonly tax: string;
  readonly taxBeforeReduction: string;
  readonly reduction: string;
  readonly taxableBase: string;
  readonly deductionUsed: string;
  readonly usedSimplified: boolean;
  readonly act: string;
}

/** Input for {@link calculateFgts}. */
export interface FgtsInput {
  readonly grossSalary: string;
  readonly category?: string | null;
}

/** Result of {@link calculateFgts}. */
export interface FgtsResult {
  readonly deposit: string;
  readonly rate: string;
  readonly act: string;
}

/** Input for {@link calculateSalary}. */
export interface SalaryInput {
  readonly grossSalary: string;
  readonly month: string;
  readonly dependents?: number | null;
  readonly alimony?: string | null;
  readonly otherDeductions?: string | null;
  readonly fgtsCategory?: string | null;
}

/** Result of {@link calculateSalary}. */
export interface SalaryResult {
  readonly grossSalary: string;
  readonly inss: string;
  readonly irpf: string;
  readonly netSalary: string;
  readonly fgts: string;
}

interface InssBracket {
  readonly lo: bigint;
  readonly hi: bigint;
  readonly rateBps: bigint; // basis points * 10 (e.g. 7.5% = 750)
}

interface InssTable {
  readonly validFrom: string;
  readonly validUntil: string;
  readonly act: string;
  readonly ceiling: bigint;
  readonly brackets: readonly InssBracket[];
}

interface IrpfBracket {
  readonly upTo: bigint | null;
  readonly rateBps: bigint; // 7.5% = 750, 27.5% = 2750
  readonly parcel: bigint; // cents
}

interface IrpfTable {
  readonly validFrom: string;
  readonly validUntil: string;
  readonly act: string;
  readonly dependentDeduction: bigint;
  readonly simplifiedDiscount: bigint;
  readonly brackets: readonly IrpfBracket[];
  readonly reductionZeroUpTo: bigint;
  readonly reductionMax: bigint;
  readonly reductionFadeUpTo: bigint;
  readonly reductionIntercept: bigint; // cents
  readonly reductionSlopeNum: bigint; // 0.133145 = 133145 / 1_000_000
  readonly reductionSlopeDen: bigint;
}

const INSS_TABLES: readonly InssTable[] = [
  {
    validFrom: "2026-01",
    validUntil: "2026-12",
    act: "Portaria Interministerial MPS/MF nº 13/2026",
    ceiling: 847555n,
    brackets: [
      { lo: 0n, hi: 162100n, rateBps: 750n },
      { lo: 162100n, hi: 290284n, rateBps: 900n },
      { lo: 290284n, hi: 435427n, rateBps: 1200n },
      { lo: 435427n, hi: 847555n, rateBps: 1400n },
    ],
  },
];

const IRPF_TABLES: readonly IrpfTable[] = [
  {
    validFrom: "2026-01",
    validUntil: "2026-12",
    act: "Lei nº 15.191/2025; Lei nº 15.270/2025",
    dependentDeduction: 18959n,
    simplifiedDiscount: 60720n,
    brackets: [
      { upTo: 242880n, rateBps: 0n, parcel: 0n },
      { upTo: 282665n, rateBps: 750n, parcel: 18216n },
      { upTo: 375105n, rateBps: 1500n, parcel: 39416n },
      { upTo: 466468n, rateBps: 2250n, parcel: 67549n },
      { upTo: null, rateBps: 2750n, parcel: 90873n },
    ],
    reductionZeroUpTo: 500000n,
    reductionMax: 31289n,
    reductionFadeUpTo: 735000n,
    reductionIntercept: 97862n,
    reductionSlopeNum: 133145n,
    reductionSlopeDen: 1000000n,
  },
];

const DECIMAL_RE = /^(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?$/u;
const MONTH_RE = /^[0-9]{4}-(0[1-9]|1[0-2])$/u;

function parseCents(fn: string, field: string, value: unknown): bigint {
  if (typeof value !== "string" || !DECIMAL_RE.test(value)) {
    throw badArgument(
      fn,
      field,
      "payroll.R1",
      `${field} must be a non-negative decimal with at most 2 decimal places`,
    );
  }
  const dot = value.indexOf(".");
  if (dot < 0) {
    return BigInt(value) * 100n;
  }
  const intPart = value.slice(0, dot);
  const frac = value.slice(dot + 1).padEnd(2, "0");
  return BigInt(intPart) * 100n + BigInt(frac);
}

function formatCents(cents: bigint): string {
  const intPart = cents / 100n;
  const fracPart = (cents % 100n).toString().padStart(2, "0");
  return `${intPart.toString()}.${fracPart}`;
}

function divHalfUp(num: bigint, den: bigint): bigint {
  return (num + den / 2n) / den;
}

function parseMonth(fn: string, value: unknown): string {
  if (typeof value !== "string" || !MONTH_RE.test(value)) {
    throw badArgument(fn, "month", "payroll.R2", "month must be in YYYY-MM format");
  }
  return value;
}

function checkKeys(
  fn: string,
  input: unknown,
  allowed: ReadonlySet<string>,
): Record<string, unknown> {
  if (!isRecord(input)) {
    throw badArgument(fn, "fields", "payroll.R1", "fields must be a record");
  }
  const rec = input as Record<string, unknown>;
  for (const key of Object.keys(rec)) {
    if (!allowed.has(key)) {
      throw badArgument(fn, key, "C-OPT-1", `unknown field: ${key}`);
    }
  }
  return rec;
}

function findInssTable(fn: string, month: string): InssTable {
  const table = INSS_TABLES.find((t) => month >= t.validFrom && month <= t.validUntil);
  if (!table) {
    throw new BrasilInterfaceError(
      "out_of_range",
      fn,
      `${fn}: no official INSS table for month ${month}`,
      { rule: "payroll.R3" },
    );
  }
  return table;
}

function findIrpfTable(fn: string, month: string): IrpfTable {
  const table = IRPF_TABLES.find((t) => month >= t.validFrom && month <= t.validUntil);
  if (!table) {
    throw new BrasilInterfaceError(
      "out_of_range",
      fn,
      `${fn}: no official IRPF table for month ${month}`,
      { rule: "payroll.R3" },
    );
  }
  return table;
}

function minBig(a: bigint, b: bigint): bigint {
  return a < b ? a : b;
}

function computeInssCents(
  grossCents: bigint,
  table: InssTable,
): { contribution: bigint; base: bigint } {
  const base = minBig(grossCents, table.ceiling);
  let total = 0n;
  for (const b of table.brackets) {
    if (base > b.lo) {
      const slice = minBig(base, b.hi) - b.lo;
      total += (slice * b.rateBps) / 10000n; // truncated to 2 decimal places
    }
  }
  return { contribution: total, base };
}

const INSS_KEYS = new Set(["grossSalary", "month"]);
const IRPF_KEYS = new Set([
  "grossSalary",
  "month",
  "inss",
  "dependents",
  "alimony",
  "otherDeductions",
]);
const FGTS_KEYS = new Set(["grossSalary", "category"]);
const SALARY_KEYS = new Set([
  "grossSalary",
  "month",
  "dependents",
  "alimony",
  "otherDeductions",
  "fgtsCategory",
]);

/** Computes the progressive employee INSS contribution for a reference month. */
export function calculateInss(input: InssInput): InssResult {
  const fn = "payroll.calculateInss";
  const rec = checkKeys(fn, input, INSS_KEYS);
  const gross = parseCents(fn, "grossSalary", rec["grossSalary"]);
  const month = parseMonth(fn, rec["month"]);
  const table = findInssTable(fn, month);
  const { contribution, base } = computeInssCents(gross, table);
  const effectiveRate = gross === 0n ? 0n : divHalfUp(contribution * 10000n, gross);
  return {
    contribution: formatCents(contribution),
    contributionBase: formatCents(base),
    ceiling: formatCents(table.ceiling),
    effectiveRate: formatCents(effectiveRate),
    act: table.act,
  };
}

interface Deductions {
  readonly inss: bigint | null;
  readonly dependents: bigint;
  readonly alimony: bigint;
  readonly other: bigint;
}

function parseDeductions(fn: string, rec: Record<string, unknown>): Deductions {
  const inssRaw = rec["inss"];
  const depRaw = rec["dependents"];
  const alimonyRaw = rec["alimony"];
  const otherRaw = rec["otherDeductions"];
  const inss = isAbsent(inssRaw) ? null : parseCents(fn, "inss", inssRaw);
  let dependents = 0n;
  if (!isAbsent(depRaw)) {
    if (typeof depRaw !== "number" || !Number.isInteger(depRaw) || depRaw < 0) {
      throw badArgument(
        fn,
        "dependents",
        "payroll.R5",
        "dependents must be a non-negative integer",
      );
    }
    dependents = BigInt(depRaw);
  }
  const alimony = isAbsent(alimonyRaw) ? 0n : parseCents(fn, "alimony", alimonyRaw);
  const other = isAbsent(otherRaw) ? 0n : parseCents(fn, "otherDeductions", otherRaw);
  return { inss, dependents, alimony, other };
}

function computeIrpf(
  fn: string,
  gross: bigint,
  month: string,
  { inss, dependents, alimony, other }: Deductions,
): IrpfResult {
  const inssCents = inss ?? computeInssCents(gross, findInssTable(fn, month)).contribution;
  const table = findIrpfTable(fn, month);

  const legalDeductions = inssCents + dependents * table.dependentDeduction + alimony + other;
  const usedSimplified = table.simplifiedDiscount > legalDeductions;
  const deductionUsed = usedSimplified ? table.simplifiedDiscount : legalDeductions;
  const taxableBase = gross > deductionUsed ? gross - deductionUsed : 0n;

  let taxBeforeReduction = 0n;
  for (const b of table.brackets) {
    if (b.upTo === null || taxableBase <= b.upTo) {
      const raw = divHalfUp(taxableBase * b.rateBps, 10000n) - b.parcel;
      taxBeforeReduction = raw > 0n ? raw : 0n;
      break;
    }
  }

  let reduction = 0n;
  if (gross <= table.reductionZeroUpTo) {
    reduction = taxBeforeReduction < table.reductionMax ? taxBeforeReduction : table.reductionMax;
  } else if (gross <= table.reductionFadeUpTo) {
    const scaledIntercept = table.reductionIntercept * table.reductionSlopeDen;
    const scaledSlope = gross * table.reductionSlopeNum;
    const rawReduction = divHalfUp(scaledIntercept - scaledSlope, table.reductionSlopeDen);
    reduction = minBig(taxBeforeReduction, rawReduction);
  }

  const tax = taxBeforeReduction - reduction;
  return {
    tax: formatCents(tax),
    taxBeforeReduction: formatCents(taxBeforeReduction),
    reduction: formatCents(reduction),
    taxableBase: formatCents(taxableBase),
    deductionUsed: formatCents(deductionUsed),
    usedSimplified,
    act: table.act,
  };
}

/** Computes monthly withheld IRRF income tax, including automatic simplified discount and Lei 15.270/2025 reduction. */
export function calculateIrpf(input: IrpfInput): IrpfResult {
  const fn = "payroll.calculateIrpf";
  const rec = checkKeys(fn, input, IRPF_KEYS);
  const gross = parseCents(fn, "grossSalary", rec["grossSalary"]);
  const month = parseMonth(fn, rec["month"]);
  return computeIrpf(fn, gross, month, parseDeductions(fn, rec));
}

function computeFgts(fn: string, fieldName: string, gross: bigint, catRaw: unknown): FgtsResult {
  const category = isAbsent(catRaw) ? "standard" : catRaw;
  if (category !== "standard" && category !== "apprentice") {
    throw badArgument(
      fn,
      fieldName,
      "payroll.R6",
      `${fieldName} must be 'standard' or 'apprentice'`,
    );
  }
  const ratePct = category === "apprentice" ? 2n : 8n;
  const deposit = (gross * ratePct) / 100n; // truncated to 2 decimal places
  return {
    deposit: formatCents(deposit),
    rate: formatCents(ratePct * 100n),
    act: "Lei nº 8.036/1990, art. 15",
  };
}

/** Computes the monthly employer FGTS deposit (8% standard or 2% apprentice). */
export function calculateFgts(input: FgtsInput): FgtsResult {
  const fn = "payroll.calculateFgts";
  const rec = checkKeys(fn, input, FGTS_KEYS);
  const gross = parseCents(fn, "grossSalary", rec["grossSalary"]);
  return computeFgts(fn, "category", gross, rec["category"]);
}

/** Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary. */
export function calculateSalary(input: SalaryInput): SalaryResult {
  const fn = "payroll.calculateSalary";
  const rec = checkKeys(fn, input, SALARY_KEYS);
  const gross = parseCents(fn, "grossSalary", rec["grossSalary"]);
  const month = parseMonth(fn, rec["month"]);
  const deductions = parseDeductions(fn, rec);
  const fgtsRes = computeFgts(fn, "fgtsCategory", gross, rec["fgtsCategory"]);
  const inssTable = findInssTable(fn, month);
  const { contribution: inssCents } = computeInssCents(gross, inssTable);
  const irpfRes = computeIrpf(fn, gross, month, { ...deductions, inss: inssCents });
  const irpfCents = parseCents(fn, "irpf", irpfRes.tax);
  const netCents = gross - inssCents - irpfCents;
  return {
    grossSalary: formatCents(gross),
    inss: formatCents(inssCents),
    irpf: irpfRes.tax,
    netSalary: formatCents(netCents),
    fgts: fgtsRes.deposit,
  };
}
