import { describe, expect, it } from "vitest";
import { freight } from "../src/index.js";

/** Every message starts with the function and says something. */
const MESSAGE = /^freight\.calculate: ./u;

const trip: freight.FreightInput = {
  date: "2026-10-15",
  table: "A",
  cargo: "granel_solido",
  axles: 7,
  distanceKm: "300",
};

function floorOf(patch: Partial<freight.FreightInput>): string {
  return freight.calculate({ ...trip, ...patch }).floor;
}

describe("freight.calculate", () => {
  it("gives the floor and the coefficients used (R6)", () => {
    expect(freight.calculate(trip)).toEqual({
      floor: "3289.82",
      ccd: "8.2316",
      cc: "820.34",
      axles: 7,
      act: "Portaria SUROC nº 22/2026",
      validFrom: "2026-09-30",
      validUntil: "2027-01-06",
    });
  });

  it("adds 92% of the distance cost of an empty return (R6)", () => {
    expect(floorOf({ emptyReturnKm: "300" })).toBe("5561.74");
    expect(floorOf({ emptyReturnKm: null })).toBe("3289.82");
  });

  it("rounds a tie up (R7)", () => {
    expect(floorOf({ axles: 3, distanceKm: "30" })).toBe("709.91");
  });

  it("uses the nearest axle column (R4)", () => {
    expect(freight.calculate({ ...trip, axles: 8 }).axles).toBe(7);
    expect(freight.calculate({ ...trip, axles: 12 }).axles).toBe(9);
    expect(freight.calculate({ ...trip, table: "B", axles: 3 }).axles).toBe(4);
    expect(freight.calculate({ ...trip, cargo: "carga_granel_pressurizada" }).axles).toBe(6);
  });

  it.each([
    [{ date: "2026-02-30" }, "invalid_input", "freight.R1", undefined],
    [{ distanceKm: "0" }, "invalid_argument", "freight.R2", "distanceKm"],
    [{ distanceKm: 300 }, "invalid_argument", "freight.R2", "distanceKm"],
    [{ emptyReturnKm: "-1" }, "invalid_argument", "freight.R2", "emptyReturnKm"],
    [{ date: "2026-09-29" }, "out_of_range", "freight.R3", undefined],
    [{ date: "2027-07-21" }, "out_of_range", "freight.R3", undefined],
    [{ axles: 1 }, "invalid_argument", "freight.R4", "axles"],
    [{ axles: 2.5 }, "invalid_argument", "freight.R4", "axles"],
    [{ table: "E" }, "invalid_argument", "freight.R5", "table"],
    [{ cargo: "madeira" }, "invalid_argument", "freight.R5", "cargo"],
    [{ axels: 7 }, "invalid_argument", "C-OPT-1", "axels"],
  ])("refuses %j", (patch, kind, rule, field) => {
    const bad = { ...trip, ...patch } as unknown as freight.FreightInput;
    expect(() => freight.calculate(bad)).toThrowError(
      expect.objectContaining({ kind, rule, ...(field === undefined ? {} : { field }) }),
    );
  });

  it.each([null, "trip", []])("refuses %j as the record", (bad) => {
    expect(() => freight.calculate(bad as unknown as freight.FreightInput)).toThrowError(
      expect.objectContaining({
        kind: "invalid_argument",
        message: expect.stringMatching(MESSAGE),
        rule: "freight.R1",
        field: "fields",
      }),
    );
  });
});
