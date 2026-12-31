import { BrasilInterfaceError } from "../errors.js";

const SCALE = 1_000_000n;
const MAX_RATE = 1_000_000;

/** Input fields for {@link calculate} (`ibsCbs.R1`-`ibsCbs.R3`). */
export interface IbsCbsInput {
  readonly baseCents: number;
  readonly cbsRate: number;
  readonly ibsUfRate: number;
  readonly ibsMunRate: number;
  readonly reductionRate: number;
}

/** Result of {@link calculate} (`ibsCbs.R3`). */
export interface IbsCbsResult {
  readonly cbsCents: number;
  readonly ibsUfCents: number;
  readonly ibsMunCents: number;
  readonly ibsTotalCents: number;
  readonly totalCents: number;
}

function isValidRate(value: number): boolean {
  return (
    typeof value === "number" && Number.isSafeInteger(value) && value >= 0 && value <= MAX_RATE
  );
}

function isValidBase(value: number): boolean {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0;
}

function mulDivHalfEven(a: bigint, b: bigint): number {
  const product = a * b;
  let q = product / SCALE;
  const r = product % SCALE;
  const twice = r * 2n;
  if (twice > SCALE || (twice === SCALE && q % 2n !== 0n)) {
    q += 1n;
  }
  return Number(q);
}

/**
 * Computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding (`ibsCbs.R1`, `ibsCbs.R2`).
 */
export function effectiveRate(nominalRate: number, reductionRate: number): number {
  if (!(isValidRate(nominalRate) && isValidRate(reductionRate))) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "ibsCbs.effectiveRate",
      "ibsCbs.effectiveRate: rates must be integers between 0 and 1000000",
      { rule: "ibsCbs.R1" },
    );
  }
  return mulDivHalfEven(BigInt(nominalRate), SCALE - BigInt(reductionRate));
}

const REQUIRED_FIELDS = [
  "baseCents",
  "cbsRate",
  "ibsUfRate",
  "ibsMunRate",
  "reductionRate",
] as const;
const ALLOWED_FIELDS: ReadonlySet<string> = new Set(REQUIRED_FIELDS);

function compareCodePoint(a: string, b: string): number {
  return a < b ? -1 : 1;
}

function readInput(raw: unknown): IbsCbsInput {
  if (raw === null || typeof raw !== "object" || Array.isArray(raw)) {
    throw new BrasilInterfaceError(
      "invalid_argument",
      "ibsCbs.calculate",
      "ibsCbs.calculate: fields must be an object",
      { field: "fields", rule: "ibsCbs.R1" },
    );
  }
  const obj = raw as Record<string, unknown>;
  for (const key of Object.keys(obj).sort(compareCodePoint)) {
    if (!ALLOWED_FIELDS.has(key)) {
      throw new BrasilInterfaceError(
        "invalid_argument",
        "ibsCbs.calculate",
        "ibsCbs.calculate: unknown field",
        {
          field: key,
          rule: "C-OPT-1",
        },
      );
    }
  }
  return obj as unknown as IbsCbsInput;
}

/**
 * Computes regular-regime CBS and IBS (UF + Municipal) amounts in cents with HALF_EVEN rounding (`ibsCbs.R1`-`ibsCbs.R3`).
 */
export function calculate(fields: IbsCbsInput): IbsCbsResult {
  const { baseCents, cbsRate, ibsUfRate, ibsMunRate, reductionRate } = readInput(fields);
  if (
    !(
      isValidBase(baseCents) &&
      isValidRate(cbsRate) &&
      isValidRate(ibsUfRate) &&
      isValidRate(ibsMunRate) &&
      isValidRate(reductionRate)
    )
  ) {
    throw new BrasilInterfaceError(
      "invalid_input",
      "ibsCbs.calculate",
      "ibsCbs.calculate: baseCents must be >= 0 and rates must be integers between 0 and 1000000",
      { rule: "ibsCbs.R1" },
    );
  }
  const base = BigInt(baseCents);
  const cbsEff = BigInt(effectiveRate(cbsRate, reductionRate));
  const ibsUfEff = BigInt(effectiveRate(ibsUfRate, reductionRate));
  const ibsMunEff = BigInt(effectiveRate(ibsMunRate, reductionRate));

  const cbsCents = mulDivHalfEven(base, cbsEff);
  const ibsUfCents = mulDivHalfEven(base, ibsUfEff);
  const ibsMunCents = mulDivHalfEven(base, ibsMunEff);
  const ibsTotalCents = ibsUfCents + ibsMunCents;
  const totalCents = cbsCents + ibsTotalCents;

  return { cbsCents, ibsUfCents, ibsMunCents, ibsTotalCents, totalCents };
}
