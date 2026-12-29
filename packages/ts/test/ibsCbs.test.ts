import { describe, expect, it } from "vitest";
import { ibsCbs } from "../src/index.js";

describe("ibsCbs", () => {
  it("computes effectiveRate with HALF_EVEN rounding", () => {
    expect(ibsCbs.effectiveRate(9000, 0)).toBe(9000);
    expect(ibsCbs.effectiveRate(9000, 600000)).toBe(3600);
    expect(ibsCbs.effectiveRate(3, 500000)).toBe(2);
    expect(ibsCbs.effectiveRate(5, 500000)).toBe(2);
    expect(() => ibsCbs.effectiveRate(-1, 0)).toThrow();
  });

  it("computes CBS and IBS amounts in cents", () => {
    expect(ibsCbs.calculate(100000, 9000, 1000, 0, 0)).toEqual({
      cbsCents: 900,
      ibsUfCents: 100,
      ibsMunCents: 0,
      ibsTotalCents: 100,
      totalCents: 1000,
    });
    expect(ibsCbs.calculate(100000, 88000, 110000, 67000, 600000)).toEqual({
      cbsCents: 3520,
      ibsUfCents: 4400,
      ibsMunCents: 2680,
      ibsTotalCents: 7080,
      totalCents: 10600,
    });
    expect(() => ibsCbs.calculate(-1, 9000, 1000, 0, 0)).toThrow();
  });
});
