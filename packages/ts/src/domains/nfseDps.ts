import { BrasilInterfaceError } from "../errors.js";
import { canonical, type Shape, trim } from "../normalise.js";

/** Input fields to build an NFS-e Nacional DPS identifier (`nfseDps.R3`). */
export interface NfseDpsIdInput {
  readonly municipalityCode: string;
  readonly inscType: string;
  readonly insc: string;
  readonly series: string;
  readonly number: string;
}

/** Parsed fields of an NFS-e Nacional DPS identifier (`TSIdDPS`, `nfseDps.R2`). */
export interface NfseDpsIdInfo {
  readonly municipalityCode: string;
  readonly inscType: string;
  readonly insc: string;
  readonly series: string;
  readonly number: string;
}

const SHAPE: Shape = {
  separators: " ",
  upper: true,
  pattern: /^DPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}$/u,
  rule: "nfseDps.R1",
};

const MUN_RE = /^[0-9]{7}$/u;
const CPF_RE = /^[0-9]{11}$/u;
const CNPJ_RE = /^[0-9A-Z]{14}$/u;
const SERIES_RE = /^[0-9]{1,5}$/u;
const NUMBER_RE = /^[0-9]{1,15}$/u;
const LOWER_RE = /[a-z]/gu;

const REQUIRED_FIELDS = ["municipalityCode", "inscType", "insc", "series", "number"] as const;
const ALLOWED_FIELDS: ReadonlySet<string> = new Set(REQUIRED_FIELDS);

function compareCodePoint(a: string, b: string): number {
  if (a < b) {
    return -1;
  }
  return a > b ? 1 : 0;
}

function readFields(raw: unknown): NfseDpsIdInput {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new BrasilInterfaceError(
      "invalid_argument",
      "nfseDps.buildId",
      "nfseDps.buildId: fields must be an object",
      { field: "fields", rule: "nfseDps.R3" },
    );
  }
  const obj = raw as Record<string, unknown>;
  for (const key of Object.keys(obj).sort(compareCodePoint)) {
    if (!ALLOWED_FIELDS.has(key)) {
      throw new BrasilInterfaceError(
        "invalid_argument",
        "nfseDps.buildId",
        "nfseDps.buildId: unknown field",
        {
          field: key,
          rule: "C-OPT-1",
        },
      );
    }
  }
  for (const name of REQUIRED_FIELDS) {
    if (typeof obj[name] !== "string") {
      throw new BrasilInterfaceError(
        "invalid_argument",
        "nfseDps.buildId",
        `nfseDps.buildId: ${name} must be a string`,
        { field: name, rule: "nfseDps.R3" },
      );
    }
  }
  return obj as unknown as NfseDpsIdInput;
}

function padInsc(tp: string, doc: string): string {
  if (tp === "1") {
    if (!CPF_RE.test(doc)) {
      throw new BrasilInterfaceError(
        "invalid_input",
        "nfseDps.buildId",
        "nfseDps.buildId: invalid CPF insc",
        {
          rule: "nfseDps.R3",
        },
      );
    }
    return `000${doc}`;
  }
  if (tp === "2") {
    if (!CNPJ_RE.test(doc)) {
      throw new BrasilInterfaceError(
        "invalid_input",
        "nfseDps.buildId",
        "nfseDps.buildId: invalid CNPJ insc",
        {
          rule: "nfseDps.R3",
        },
      );
    }
    return doc;
  }
  throw new BrasilInterfaceError(
    "invalid_input",
    "nfseDps.buildId",
    "nfseDps.buildId: invalid inscType",
    {
      rule: "nfseDps.R3",
    },
  );
}

/** Whether `value` is a valid 45-char NFS-e Nacional DPS identifier (`nfseDps.R1`). */
export function isValidId(value: string): boolean {
  return canonical(value, SHAPE) !== undefined;
}

/** Parses a valid 45-char DPS identifier into its fields (`nfseDps.R1`, `nfseDps.R2`). */
export function parseId(value: string): NfseDpsIdInfo {
  const s = canonical(value, SHAPE);
  if (s === undefined) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "nfseDps.parseId",
      "nfseDps.parseId: invalid NFS-e DPS identifier",
      { rule: "nfseDps.R1" },
    );
  }
  const municipalityCode = s.slice(3, 10);
  const inscType = s.slice(10, 11);
  const rawInsc = s.slice(11, 25);
  const insc = inscType === "1" ? rawInsc.slice(3) : rawInsc;
  const series = s.slice(25, 30);
  const number = s.slice(30, 45);
  return { municipalityCode, inscType, insc, series, number };
}

/** Builds a 45-char NFS-e Nacional DPS identifier from its fields (`nfseDps.R3`). */
export function buildId(fields: NfseDpsIdInput): string {
  const checked = readFields(fields);
  const mun = trim(checked.municipalityCode);
  const tp = trim(checked.inscType);
  const doc = trim(checked.insc).replace(LOWER_RE, (c) => c.toUpperCase());
  const ser = trim(checked.series);
  const num = trim(checked.number);

  if (!MUN_RE.test(mun)) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "nfseDps.buildId",
      "nfseDps.buildId: invalid municipalityCode",
      {
        rule: "nfseDps.R3",
      },
    );
  }
  const paddedInsc = padInsc(tp, doc);
  if (!(SERIES_RE.test(ser) && NUMBER_RE.test(num))) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "nfseDps.buildId",
      "nfseDps.buildId: invalid series or number",
      {
        rule: "nfseDps.R3",
      },
    );
  }
  return `DPS${mun}${tp}${paddedInsc}${ser.padStart(5, "0")}${num.padStart(15, "0")}`;
}
