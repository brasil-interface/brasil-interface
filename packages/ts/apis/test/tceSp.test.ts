import { afterEach, describe, expect, it, vi } from "vitest";
import * as tceSp from "../src/domains/tceSp.js";
import type { BrasilInterfaceApiError } from "../src/errors.js";
import { NOT_RECORDS, refusal } from "./calls.js";

function bad(field: string, rule = "tceSp.R2"): Partial<BrasilInterfaceApiError> {
  return { kind: "invalid_argument", field, rule };
}

describe("tceSp", () => {
  it("validates query object and field rules before any request", async () => {
    const spy = vi.spyOn(globalThis, "fetch");
    try {
      await expect(tceSp.listRevenues(null as never)).rejects.toMatchObject(bad("query"));
      await expect(tceSp.listRevenues([] as never)).rejects.toMatchObject(bad("query"));
      await expect(
        tceSp.listRevenues({ municipality: "alfa", year: 2024, month: 1, extra: 1 } as never),
      ).rejects.toMatchObject(bad("extra", "C-OPT-1"));
      await expect(
        tceSp.listRevenues({ municipality: 123 as never, year: 2024, month: 1 }),
      ).rejects.toMatchObject(bad("municipality"));
      await expect(
        tceSp.listRevenues({ municipality: "a".repeat(257), year: 2024, month: 1 }),
      ).rejects.toMatchObject(bad("municipality"));
      await expect(
        tceSp.listRevenues({ municipality: "alfa/beta", year: 2024, month: 1 }),
      ).rejects.toMatchObject(bad("municipality"));
      await expect(
        tceSp.listRevenues({ municipality: "alfa", year: 2024.5, month: 1 }),
      ).rejects.toMatchObject(bad("year"));
      await expect(
        tceSp.listRevenues({ municipality: "alfa", year: 2101, month: 1 }),
      ).rejects.toMatchObject(bad("year"));
      await expect(
        tceSp.listRevenues({ municipality: "alfa", year: 2024, month: 0 }),
      ).rejects.toMatchObject(bad("month"));
      await expect(
        tceSp.listRevenues({ municipality: "alfa", year: 2024, month: "1" as never }),
      ).rejects.toMatchObject(bad("month"));
      expect(spy).not.toHaveBeenCalled();
    } finally {
      spy.mockRestore();
    }
  });

  it("checks options before query", async () => {
    const spy = vi.spyOn(globalThis, "fetch");
    try {
      await expect(
        tceSp.listRevenues({ municipality: "bad!", year: 1, month: 99 }, { timeout: 0 }),
      ).rejects.toMatchObject(bad("timeout", "C-NET-2"));
      expect(spy).not.toHaveBeenCalled();
    } finally {
      spy.mockRestore();
    }
  });
});

describe("tceSp queries that are not a record (tceSp.R2)", () => {
  afterEach(() => vi.restoreAllMocks());

  it("names the field query, before any request", async () => {
    for (const query of NOT_RECORDS) {
      const got = await refusal(() => tceSp.listRevenues(query as never));
      expect(got).toEqual(["invalid_argument", "query", "tceSp.R2", 0]);
    }
  });
});
