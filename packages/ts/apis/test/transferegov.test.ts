import { afterEach, describe, expect, it, vi } from "vitest";
import * as transferegov from "../src/domains/transferegov.js";
import { BrasilInterfaceApiError } from "../src/errors.js";
import { answer, recording, refusal } from "./calls.js";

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

describe("the request and the pages of transferegov (transferegov.R1, R2, R4)", () => {
  afterEach(() => vi.restoreAllMocks());

  it.each([
    [{ year: null, beneficiaryCnpj: null, page: null }, "", 0],
    [{ year: 2020 }, "&ano_plano_acao=eq.2020", 0],
    [{ year: 9999, page: 1_000_000 }, "&ano_plano_acao=eq.9999", 99_999_900],
    [
      { beneficiaryCnpj: " 12.abc.345/01de-35 ", page: 2 },
      "&cnpj_beneficiario_plano_acao=eq.12ABC34501DE35",
      100,
    ],
  ])("sends the filters of %j, and none for null", async (query, filters, offset) => {
    const urls = answer("[]");
    expect(await transferegov.listActionPlans(query)).toEqual({ items: [], hasMore: false });
    const [, sent] = (urls()[0] ?? "").split(",id_programa");
    expect(sent).toBe(`${filters}&order=id_plano_acao.asc&limit=101&offset=${offset}`);
  });

  it("refuses a CNPJ with text before or after it, before any request", async () => {
    for (const cnpj of [
      "x11222333000181",
      "11222333000181x",
      "112223330001811",
      "1122233300018x",
    ]) {
      const got = await refusal(() => transferegov.listActionPlans({ beneficiaryCnpj: cnpj }));
      expect(got).toEqual(["invalid_argument", "beneficiaryCnpj", "transferegov.R1", 0]);
    }
  });

  it("has no next page when exactly 100 rows come", async () => {
    const [row] = recording("transferegov", "planos-acao-pagina").body as unknown[];
    for (const [count, hasMore] of [
      [99, false],
      [100, false],
      [101, true],
    ] as const) {
      answer(JSON.stringify(Array.from({ length: count }, () => row)));
      const page = await transferegov.listActionPlans({});
      expect([page.items.length, page.hasMore]).toEqual([Math.min(count, 100), hasMore]);
    }
  });
});
