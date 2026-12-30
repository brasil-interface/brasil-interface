import { BrasilInterfaceError } from "../errors.js";
import { canonical, type Shape, trim } from "../normalise.js";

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
      "invalid NFS-e DPS identifier",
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
export function buildId(
  municipalityCode: string,
  inscType: string,
  insc: string,
  series: string,
  number: string,
): string {
  if (
    typeof municipalityCode !== "string" ||
    typeof inscType !== "string" ||
    typeof insc !== "string" ||
    typeof series !== "string" ||
    typeof number !== "string"
  ) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "nfseDps.buildId",
      "all DPS identifier fields must be strings",
      { rule: "nfseDps.R3" },
    );
  }
  const mun = trim(municipalityCode);
  const tp = trim(inscType);
  const doc = trim(insc).replace(/[a-z]/gu, (c) => c.toUpperCase());
  const ser = trim(series);
  const num = trim(number);

  if (!/^[0-9]{7}$/u.test(mun)) {
    throw new BrasilInterfaceError("invalid_input", "nfseDps.buildId", "invalid municipalityCode", {
      rule: "nfseDps.R3",
    });
  }
  let paddedInsc: string;
  if (tp === "1") {
    if (!/^[0-9]{11}$/u.test(doc)) {
      throw new BrasilInterfaceError("invalid_input", "nfseDps.buildId", "invalid CPF insc", {
        rule: "nfseDps.R3",
      });
    }
    paddedInsc = `000${doc}`;
  } else if (tp === "2") {
    if (!/^[0-9A-Z]{14}$/u.test(doc)) {
      throw new BrasilInterfaceError("invalid_input", "nfseDps.buildId", "invalid CNPJ insc", {
        rule: "nfseDps.R3",
      });
    }
    paddedInsc = doc;
  } else {
    throw new BrasilInterfaceError("invalid_input", "nfseDps.buildId", "invalid inscType", {
      rule: "nfseDps.R3",
    });
  }
  if (!/^[0-9]{1,5}$/u.test(ser) || !/^[0-9]{1,15}$/u.test(num)) {
    throw new BrasilInterfaceError("invalid_input", "nfseDps.buildId", "invalid series or number", {
      rule: "nfseDps.R3",
    });
  }
  return `DPS${mun}${tp}${paddedInsc}${ser.padStart(5, "0")}${num.padStart(15, "0")}`;
}
