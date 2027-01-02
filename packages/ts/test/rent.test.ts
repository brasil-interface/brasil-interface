import { describe, expect, it } from "vitest";
import { rent } from "../src/index.js";
import { thrown } from "./helpers.js";

const FLAT = Array.from({ length: 12 }, () => "0.00");

describe("rent", () => {
  it("multiplies the monthly changes and rounds half up", () => {
    expect(
      rent.adjust(
        "1000.00",
        Array.from(FLAT, () => "1"),
      ),
    ).toEqual({
      amount: "1126.83",
      factor: "1.12682503",
    });
    expect(rent.adjust("1.00", ["0.5", ...FLAT.slice(1)]).amount).toBe("1.01");
  });

  it("lowers the rent when the index falls", () => {
    expect(rent.adjust("1000.00", ["-10", ...FLAT.slice(1)]).amount).toBe("900.00");
  });

  it("checks the changes, then the amount, then the limit", () => {
    expect(thrown(() => rent.adjust("x", ["x"]))).toMatchObject({ rule: "rent.R2" });
    expect(thrown(() => rent.adjust("x", []))).toMatchObject({ rule: "rent.R3" });
    expect(thrown(() => rent.adjust("x", FLAT))).toMatchObject({ rule: "rent.R1" });
    for (const [amount, rate] of [
      ["1000000000000.00", "-50"],
      ["999999999999.99", "0.01"],
    ] as const) {
      expect(thrown(() => rent.adjust(amount, [rate, ...FLAT.slice(1)]))).toMatchObject({
        kind: "out_of_range",
        rule: "rent.R8",
      });
    }
  });

  it("refuses changes that are not a list as rent.R2", () => {
    for (const rates of [null, "0.52", { length: 12 }]) {
      expect(thrown(() => rent.adjust("1000.00", rates as never))).toMatchObject({
        kind: "invalid_argument",
        rule: "rent.R2",
        field: "monthlyRates",
      });
    }
  });
});
