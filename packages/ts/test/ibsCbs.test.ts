import { describe, expect, it } from "vitest";
import { ibsCbs } from "../src/index.js";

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
});
