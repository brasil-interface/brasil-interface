import { describe, expect, it } from "vitest";
import * as transferegov from "../src/domains/transferegov.js";
import { BrasilInterfaceApiError } from "../src/errors.js";

describe("transferegov.listActionPlans", () => {
  it.each([
    [null, "query", "transferegov.R1"],
    [[], "query", "transferegov.R1"],
    ["bad", "query", "transferegov.R1"],
    [{ foo: 1 }, "foo", "C-OPT-1"],
    [{ year: "2024" }, "year", "transferegov.R1"],
    [{ year: 2024.5 }, "year", "transferegov.R1"],
    [{ year: true }, "year", "transferegov.R1"],
    [{ year: 2019 }, "year", "transferegov.R1"],
    [{ year: 10_000 }, "year", "transferegov.R1"],
    [{ beneficiaryCnpj: 123 }, "beneficiaryCnpj", "transferegov.R1"],
    [{ beneficiaryCnpj: "12\ud80034" }, "beneficiaryCnpj", "transferegov.R1"],
    [{ beneficiaryCnpj: "x".repeat(257) }, "beneficiaryCnpj", "transferegov.R1"],
    [{ beneficiaryCnpj: "123" }, "beneficiaryCnpj", "transferegov.R1"],
    [{ page: "1" }, "page", "transferegov.R1"],
    [{ page: 1.5 }, "page", "transferegov.R1"],
    [{ page: 0 }, "page", "transferegov.R1"],
    [{ page: 1_000_001 }, "page", "transferegov.R1"],
  ])("refuses %j naming %s (%s)", async (query, field, rule) => {
    const error = await transferegov
      .listActionPlans(query as unknown as transferegov.ActionPlanQuery)
      .catch((caught: unknown) => caught);
    expect(error).toBeInstanceOf(BrasilInterfaceApiError);
    expect(error).toMatchObject({ kind: "invalid_argument", field, rule });
  });

  it("treats null query fields as absent", async () => {
    const error = await transferegov
      .listActionPlans({ year: null, beneficiaryCnpj: null, page: null }, { baseUrl: "/relative" })
      .catch((caught: unknown) => caught);
    expect(error).toBeInstanceOf(BrasilInterfaceApiError);
    expect(error).toMatchObject({ kind: "invalid_argument", field: "baseUrl" });
  });
});
