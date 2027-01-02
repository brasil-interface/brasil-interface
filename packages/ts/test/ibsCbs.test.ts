import { describe, expect, it } from "vitest";
import { ibsCbs } from "../src/index.js";
import { thrown } from "./helpers.js";

/** Every message starts with the function and says something. */
const MESSAGE = /^ibsCbs\.calculate: ./u;
const INPUT = { baseCents: 100, cbsRate: 9000, ibsUfRate: 1000, ibsMunRate: 0, reductionRate: 0 };
/** One more than each field can be. */
const MAX_OF: Readonly<Record<string, number>> = {
  baseCents: Number.MAX_SAFE_INTEGER + 1,
  cbsRate: 1_000_001,
  ibsUfRate: 1_000_001,
  ibsMunRate: 1_000_001,
  reductionRate: 1_000_001,
};

describe("ibsCbs", () => {
  it("computes effectiveRate with HALF_EVEN rounding", () => {
    expect(ibsCbs.effectiveRate(9000, 0)).toBe(9000);
    expect(ibsCbs.effectiveRate(9000, 600_000)).toBe(3600);
    expect(ibsCbs.effectiveRate(3, 500_000)).toBe(2);
    expect(ibsCbs.effectiveRate(5, 500_000)).toBe(2);
    expect(ibsCbs.effectiveRate(1, 300_000)).toBe(1);
    expect(() => ibsCbs.effectiveRate(-1, 0)).toThrow();
  });

  it("computes CBS and IBS amounts in cents", () => {
    expect(
      ibsCbs.calculate({
        baseCents: 100_000,
        cbsRate: 9000,
        ibsUfRate: 1000,
        ibsMunRate: 0,
        reductionRate: 0,
      }),
    ).toEqual({
      cbsCents: 900,
      ibsUfCents: 100,
      ibsMunCents: 0,
      ibsTotalCents: 100,
      totalCents: 1000,
    });
    expect(
      ibsCbs.calculate({
        baseCents: 100_000,
        cbsRate: 88_000,
        ibsUfRate: 110_000,
        ibsMunRate: 67_000,
        reductionRate: 600_000,
      }),
    ).toEqual({
      cbsCents: 3520,
      ibsUfCents: 4400,
      ibsMunCents: 2680,
      ibsTotalCents: 7080,
      totalCents: 10_600,
    });
    for (const bad of [
      null,
      [],
      "bad",
      {
        baseCents: 100,
        cbsRate: 0,
        ibsUfRate: 0,
        ibsMunRate: 0,
        reductionRate: 0,
        extra: 1,
      },
      {
        baseCents: -1,
        cbsRate: 9000,
        ibsUfRate: 1000,
        ibsMunRate: 0,
        reductionRate: 0,
      },
    ]) {
      expect(() => ibsCbs.calculate(bad as ibsCbs.IbsCbsInput)).toThrow();
    }
  });

  it("leaves an odd amount alone when the rest is under one half (ibsCbs.R2)", () => {
    expect(ibsCbs.effectiveRate(3, 600_000)).toBe(1);
  });

  it("takes each rate from 0 to 1000000 and a base from 0 (ibsCbs.R1)", () => {
    const zero = { ibsUfRate: 0, ibsMunRate: 0, reductionRate: 0 };
    expect(ibsCbs.calculate({ baseCents: 7, cbsRate: 1_000_000, ...zero }).cbsCents).toBe(7);
    expect(ibsCbs.calculate({ baseCents: 0, cbsRate: 9000, ...zero }).totalCents).toBe(0);
  });

  it.each(["baseCents", "cbsRate", "ibsUfRate", "ibsMunRate", "reductionRate"])(
    "refuses a %s that is not a whole number in its range (ibsCbs.R1)",
    (name) => {
      for (const value of [-1, 0.5, Number.NaN, "1", null, undefined, MAX_OF[name]]) {
        expect(thrown(() => ibsCbs.calculate({ ...INPUT, [name]: value } as never))).toMatchObject({
          kind: "invalid_input",
          function: "ibsCbs.calculate",
          rule: "ibsCbs.R1",
        });
      }
    },
  );

  it("refuses either rate of effectiveRate out of its range (ibsCbs.R1)", () => {
    for (const value of [-1, 0.5, 1_000_001, "1"] as number[]) {
      for (const [nominal = 0, reduction = 0] of [
        [value, 0],
        [0, value],
      ]) {
        expect(thrown(() => ibsCbs.effectiveRate(nominal, reduction))).toMatchObject({
          kind: "invalid_input",
          function: "ibsCbs.effectiveRate",
          rule: "ibsCbs.R1",
        });
      }
    }
  });

  it.each([
    [null, "fields", "ibsCbs.R1"],
    [[], "fields", "ibsCbs.R1"],
    ["bad", "fields", "ibsCbs.R1"],
    [{ ...INPUT, rate: 1 }, "rate", "C-OPT-1"],
  ])("names the field and the rule when the record is %j", (fields, field, rule) => {
    expect(thrown(() => ibsCbs.calculate(fields as never))).toMatchObject({
      kind: "invalid_argument",
      function: "ibsCbs.calculate",
      message: expect.stringMatching(MESSAGE),
      rule,
      field,
    });
  });
});
