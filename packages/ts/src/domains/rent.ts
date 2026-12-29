import { BrasilInterfaceError, badArgument } from "../errors.js";
import { bounded } from "../normalise.js";

/** What {@link adjust} returns. */
export interface RentAdjustment {
  /** The adjusted rent, with two places: `"1093.00"`. */
  amount: string;
  /** The accumulated factor of the index, with eight places: `"1.09299949"`. */
  factor: string;
}

const FN = "rent.adjust";
const AMOUNT = /^(?<whole>[0-9]+)(?:\.(?<cents>[0-9]{1,2}))?$/u;
const RATE = /^(?<sign>-?)(?<whole>[0-9]{1,3})(?:\.(?<places>[0-9]{1,10}))?$/u;
/** 100%, in the unit of {@link rateOf}. */
const ONE = 10n ** 12n;
const FACTOR_PLACES = 8;
const LIMIT = 10n ** 14n; // R8, in centavos

/** A monthly change of R2 in units of 0.0000000001%, or undefined when it is not one. */
function rateOf(value: unknown): bigint | undefined {
  const match = typeof value === "string" ? RATE.exec(value) : null;
  if (match === null) {
    return undefined;
  }
  const { sign, whole, places = "" } = match.groups as Record<string, string>;
  const rate = BigInt(`${sign}${whole}${places.padEnd(10, "0")}`);
  return rate > -ONE ? rate : undefined;
}

/** `n / d`, rounded half up. */
function rounded(n: bigint, d: bigint): bigint {
  return (2n * n + d) / (2n * d);
}

/** A whole number of units as a decimal with `places` places. */
function decimal(units: bigint, places: number): string {
  const text = String(units).padStart(places + 1, "0");
  return `${text.slice(0, -places)}.${text.slice(-places)}`;
}

/** The exact product of the monthly changes (R2 to R4), rounded to eight places (R5). */
function factorOf(monthlyRates: readonly string[]): bigint {
  const rates = Array.isArray(monthlyRates) ? Array.from(monthlyRates, rateOf) : [undefined];
  if (rates.includes(undefined)) {
    throw badArgument(FN, "monthlyRates", "rent.R2", "monthlyRates must be a list like 0.52");
  }
  if (rates.length < 12 || rates.length > 600) {
    throw badArgument(FN, "monthlyRates", "rent.R3", "monthlyRates must have 12 to 600 months");
  }
  const product = (rates as bigint[]).reduce((all, rate) => all * (ONE + rate), 1n);
  return rounded(product * 10n ** BigInt(FACTOR_PLACES), ONE ** BigInt(rates.length));
}

/**
 * The rent adjusted by the accumulated change of a price index, by the method of the Banco Central (rent.R4).
 * `amount` is the rent of today, like `"1500.00"`. `monthlyRates` lists the change of each month in percent, like
 * `"0.52"`, from 12 to 600 months; `bcbSgs.ipca` gives them for the IPCA. A fall of the index lowers the rent (rent.R7).
 * Throws {@link BrasilInterfaceError}: `invalid_argument` for bad `monthlyRates`, `invalid_input` for a bad amount,
 * `out_of_range` for a rent of one trillion or more.
 */
export function adjust(amount: string, monthlyRates: readonly string[]): RentAdjustment {
  const factor = factorOf(monthlyRates);
  const match = AMOUNT.exec(bounded(amount) ?? "");
  if (match === null) {
    throw new BrasilInterfaceError("invalid_input", FN, `${FN}: amount is not like 1234.5`, {
      rule: "rent.R1",
    });
  }
  const { whole, cents = "" } = match.groups as Record<string, string>;
  const today = BigInt(`${whole}${cents.padEnd(2, "0")}`);
  const adjusted = rounded(today * factor, 10n ** BigInt(FACTOR_PLACES));
  if (today >= LIMIT || adjusted >= LIMIT) {
    throw new BrasilInterfaceError("out_of_range", FN, `${FN}: the rent is one trillion or more`, {
      rule: "rent.R8",
    });
  }
  return { amount: decimal(adjusted, 2), factor: decimal(factor, FACTOR_PLACES) };
}
