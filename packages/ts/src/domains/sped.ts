import { BrasilInterfaceError } from "../errors.js";
import { trim } from "../normalise.js";

/** One structural issue found in an unsigned SPED EFD-ICMS/IPI file. */
export interface SpedIssue {
  readonly line: number;
  readonly register: string;
  readonly code: string;
  readonly message: string;
}

/** Result of {@link checkStructure}. */
export interface SpedCheckResult {
  readonly valid: boolean;
  readonly lineCount: number;
  readonly issues: readonly SpedIssue[];
}

const REG_RE = /^[0-9A-Z]{4}$/u;
const DIGITS_RE = /^[0-9]+$/u;
const DATE8_RE = /^([0-9]{2})([0-9]{2})([0-9]{4})$/u;

function isLeap(y: number): boolean {
  return (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
}

function daysInMonth(y: number, m: number): number {
  if (m === 2) {
    return isLeap(y) ? 29 : 28;
  }
  return m === 4 || m === 6 || m === 9 || m === 11 ? 30 : 31;
}

function parseDdmmyyyy(s: string): number | null {
  const d = Number(s.slice(0, 2));
  const mo = Number(s.slice(2, 4));
  const y = Number(s.slice(4, 8));
  if (y < 1 || mo < 1 || mo > 12 || d < 1 || d > daysInMonth(y, mo)) {
    return null;
  }
  return y * 10000 + mo * 100 + d;
}

/** Checks the envelope structure and line/register counts of an unsigned pipe-delimited SPED EFD-ICMS/IPI file (before digital signing). */
export function checkStructure(value: string): SpedCheckResult {
  const fn = "sped.checkStructure";
  if (typeof value !== "string" || trim(value) === "") {
    throw new BrasilInterfaceError(
      "invalid_input",
      fn,
      `${fn}: SPED content must be a non-empty string`,
      {
        rule: "sped.R1",
      },
    );
  }

  const normalized = value.replace(/\r\n/gu, "\n");
  const lines = normalized.endsWith("\n")
    ? normalized.slice(0, -1).split("\n")
    : normalized.split("\n");
  const lineCount = lines.length;
  const issues: SpedIssue[] = [];
  const counts = new Map<string, number>();
  const blockCounts = new Map<string, number>();

  interface ParsedLine {
    readonly lineNo: number;
    readonly register: string;
    readonly fields: readonly string[];
  }
  const parsed: ParsedLine[] = [];

  for (let i = 0; i < lineCount; i += 1) {
    const raw = lines[i] as string;
    const lineNo = i + 1;
    if (!raw.startsWith("|") || !raw.endsWith("|") || raw.length < 2) {
      issues.push({
        line: lineNo,
        register: "",
        code: "bad_framing",
        message: "line must start and end with '|'",
      });
      continue;
    }
    const fields = raw.slice(1, -1).split("|");
    const reg = fields[0] as string;
    if (!REG_RE.test(reg)) {
      issues.push({
        line: lineNo,
        register: reg,
        code: "bad_register",
        message: `invalid register code: ${reg}`,
      });
      continue;
    }
    counts.set(reg, (counts.get(reg) ?? 0) + 1);
    const blk = reg.slice(0, 1);
    blockCounts.set(blk, (blockCounts.get(blk) ?? 0) + 1);
    parsed.push({ lineNo, register: reg, fields });
  }

  const first = parsed[0];
  if (first?.lineNo !== 1 || first.register !== "0000") {
    issues.push({
      line: 1,
      register: first?.register ?? "",
      code: "missing_opening",
      message: "first line must be register 0000",
    });
  }
  const last = parsed[parsed.length - 1];
  if (!last || last.lineNo !== lineCount || last.register !== "9999") {
    issues.push({
      line: lineCount,
      register: last?.register ?? "",
      code: "missing_closing",
      message: "last line must be register 9999",
    });
  }

  const seen9900 = new Set<string>();
  const has9900 = (counts.get("9900") ?? 0) > 0;

  for (const row of parsed) {
    if (row.register === "0000") {
      const dtIniRaw = row.fields[3] ?? "";
      const dtFinRaw = row.fields[4] ?? "";
      if (DATE8_RE.test(dtIniRaw) && DATE8_RE.test(dtFinRaw)) {
        const ini = parseDdmmyyyy(dtIniRaw);
        const fin = parseDdmmyyyy(dtFinRaw);
        if (ini === null || fin === null) {
          issues.push({
            line: row.lineNo,
            register: "0000",
            code: "invalid_date_range",
            message: "invalid DT_INI or DT_FIN date",
          });
        } else if (ini > fin) {
          issues.push({
            line: row.lineNo,
            register: "0000",
            code: "invalid_date_range",
            message: "DT_INI is after DT_FIN",
          });
        }
      }
    } else if (row.register === "9900") {
      const target = row.fields[1] ?? "";
      const declaredRaw = row.fields[2] ?? "";
      if (seen9900.has(target)) {
        issues.push({
          line: row.lineNo,
          register: "9900",
          code: "duplicate_register_count",
          message: `duplicate 9900 count for register ${target}`,
        });
      } else {
        seen9900.add(target);
      }
      const actual = counts.get(target) ?? 0;
      const declared = DIGITS_RE.test(declaredRaw) ? Number(declaredRaw) : -1;
      if (declared !== actual) {
        issues.push({
          line: row.lineNo,
          register: "9900",
          code: "register_count_mismatch",
          message: `register ${target} count mismatch: declared ${declaredRaw}, actual ${actual}`,
        });
      }
    } else if (row.register.endsWith("990")) {
      const blk = row.register.slice(0, 1);
      const actual = blockCounts.get(blk) as number;
      const declaredRaw = row.fields[1] ?? "";
      const declared = DIGITS_RE.test(declaredRaw) ? Number(declaredRaw) : -1;
      if (declared !== actual) {
        const code = row.register === "9990" ? "block9_count_mismatch" : "block_count_mismatch";
        issues.push({
          line: row.lineNo,
          register: row.register,
          code,
          message: `block ${blk} count mismatch: declared ${declaredRaw}, actual ${actual}`,
        });
      }
    } else if (row.register === "9999") {
      const declaredRaw = row.fields[1] ?? "";
      const declared = DIGITS_RE.test(declaredRaw) ? Number(declaredRaw) : -1;
      if (declared !== lineCount) {
        issues.push({
          line: row.lineNo,
          register: "9999",
          code: "line_count_mismatch",
          message: `line count mismatch: declared ${declaredRaw}, actual ${lineCount}`,
        });
      }
    }
  }

  if (has9900) {
    for (const reg of [...counts.keys()].sort((a, b) => a.localeCompare(b, "en"))) {
      if (!seen9900.has(reg)) {
        issues.push({
          line: 0,
          register: reg,
          code: "missing_register_count",
          message: `missing 9900 count for register ${reg}`,
        });
      }
    }
  }

  return { valid: issues.length === 0, lineCount, issues };
}
