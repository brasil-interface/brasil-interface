import { BrasilInterfaceError, badArgument } from "../errors.js";
import { freightFreight } from "../generated/freightFreight.js";
import { parseDay } from "../isoDate.js";

/** A trip for {@link calculate}. */
export interface FreightInput {
  /** The day of the trip, `YYYY-MM-DD`. */
  readonly date: string;
  /** The ANTT table: `A`, `B`, `C` or `D` (freight.R5). */
  readonly table: string;
  /** The cargo type, like `granel_solido` (freight.R5). */
  readonly cargo: string;
  /** Every axle of the vehicle combination, 2 or more (freight.R4). */
  readonly axles: number;
  /** The loaded distance, like `"300"` or `"123.4"`. */
  readonly distanceKm: string;
  /** The distance of the empty return, when its payment is due. */
  readonly emptyReturnKm?: string | null;
}

/** What {@link calculate} returns. */
export interface FreightResult {
  /** The minimum freight floor in reais: `"3289.82"`. */
  floor: string;
  /** The distance coefficient, in reais per kilometre. */
  ccd: string;
  /** The loading and unloading coefficient, in reais. */
  cc: string;
  /** The axle column used, which can differ from the count asked (freight.R4). */
  axles: number;
  /** The official act of the table. */
  act: string;
  /** The first day of the table. */
  validFrom: string;
  /** The last day of the table. */
  validUntil: string;
}

const FN = "freight.calculate";
const DISTANCE = /^(?<whole>[0-9]{1,6})(?:\.(?<places>[0-9]{1,3}))?$/u;
const FIELDS = new Set(["date", "table", "cargo", "axles", "distanceKm", "emptyReturnKm"]);
/** One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01. */
const CENT = 10n ** 7n;

/** A distance in metres (R2), or undefined when it is not one. */
function metresOf(value: unknown): bigint | undefined {
  const match = typeof value === "string" ? DISTANCE.exec(value) : null;
  if (match === null) {
    return undefined;
  }
  const { whole, places = "" } = match.groups as Record<string, string>;
  return BigInt(`${whole}${places.padEnd(3, "0")}`);
}

function checkFields(fields: unknown): void {
  if (fields === null || typeof fields !== "object" || Array.isArray(fields)) {
    throw badArgument(FN, "fields", "freight.R1", "fields must be an object");
  }
  for (const key of Object.keys(fields)) {
    if (!FIELDS.has(key)) {
      throw badArgument(FN, key, "C-OPT-1", "unknown field");
    }
  }
}

/** The coefficients in force on `date` for the vehicle and the cargo (R3 to R5). */
function rowFor({ date, table, cargo, axles }: FreightInput) {
  const inForce = freightFreight.filter((r) => r[0] <= date && date <= r[1]);
  if (inForce.length === 0) {
    throw new BrasilInterfaceError(
      "out_of_range",
      FN,
      `${FN}: no official table for this date in this version`,
      { rule: "freight.R3" },
    );
  }
  if (!Number.isInteger(axles) || axles < 2) {
    throw badArgument(FN, "axles", "freight.R4", "axles must be a whole number, 2 or more");
  }
  const ofTable = inForce.filter((r) => r[3] === table);
  if (ofTable.length === 0) {
    throw badArgument(FN, "table", "freight.R5", "table must be A, B, C or D");
  }
  const ofCargo = ofTable.filter((r) => r[4] === cargo);
  const [first] = ofCargo;
  if (first === undefined) {
    throw badArgument(FN, "cargo", "freight.R5", "unknown cargo type");
  }
  // From fewer to more axles: the last column up to the count asked, or else the first one (R4).
  return ofCargo.filter((r) => Number(r[5]) <= axles).at(-1) ?? first;
}

/**
 * The minimum price of a full-load truck trip, by the ANTT table in force on the day (freight.R3, freight.R6).
 * The toll is not part of it and is paid on top.
 * Throws {@link BrasilInterfaceError}: `invalid_input` for a bad `date`, `out_of_range` for a day with no official table
 * in this version, `invalid_argument` for any other bad field.
 */
export function calculate(fields: FreightInput): FreightResult {
  checkFields(fields);
  if (parseDay(fields.date) === undefined) {
    throw new BrasilInterfaceError(
      "invalid_input",
      FN,
      `${FN}: date is not a real YYYY-MM-DD day`,
      {
        rule: "freight.R1",
      },
    );
  }
  const loaded = metresOf(fields.distanceKm);
  if (loaded === undefined || loaded === 0n) {
    throw badArgument(FN, "distanceKm", "freight.R2", "distanceKm must be above zero, like 123.4");
  }
  const empty = metresOf(fields.emptyReturnKm ?? "0");
  if (empty === undefined) {
    throw badArgument(FN, "emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4");
  }
  const [validFrom, validUntil, act, , , column, ccd, cc] = rowFor(fields);
  const perKm = BigInt(ccd.replace(".", ""));
  const sum = (loaded * 100n + empty * 92n) * perKm + BigInt(cc.replace(".", "")) * CENT;
  const cents = String((sum + CENT / 2n) / CENT);
  const floor = `${cents.slice(0, -2)}.${cents.slice(-2)}`;
  return { floor, ccd, cc, axles: Number(column), act, validFrom, validUntil };
}
