import { afterEach, describe, expect, it, vi } from "vitest";
import { aneel } from "../src/index.js";
import { answer, NOT_RECORDS, refusal } from "./calls.js";

function reply(status: number, body: unknown): Response {
  return new Response(typeof body === "string" ? body : JSON.stringify(body), { status });
}

describe("aneel", () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it("defaults page to 1 and checks bad page values before fetching", async () => {
    const fetchSpy = vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(
      reply(200, {
        success: true,
        result: {
          total: 1,
          records: [
            {
              _id: 1,
              DatGeracaoConjuntoDados: "2026-06-01",
              DatCompetencia: "2026-01-01",
              NomBandeiraAcionada: "Verde",
              VlrAdicionalBandeira: ",00",
            },
          ],
        },
      }),
    );
    const page = await aneel.listTariffFlags();
    expect(page.hasMore).toBe(false);
    expect(page.items).toHaveLength(1);
    expect(fetchSpy).toHaveBeenCalledTimes(1);

    await expect(aneel.listTariffFlags(0)).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "page",
    });
    await expect(aneel.listTariffFlags(1.5)).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "page",
    });
  });

  it("rejects bad searchDatasets inputs before fetching", async () => {
    const fetchSpy = vi.spyOn(globalThis, "fetch");
    await expect(
      aneel.searchDatasets(null as unknown as aneel.AneelDatasetSearchQuery),
    ).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "query",
    });
    await expect(
      aneel.searchDatasets({
        query: "energia",
        extra: 1,
      } as unknown as aneel.AneelDatasetSearchQuery),
    ).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "extra",
    });
    await expect(aneel.searchDatasets({ query: "\ud800" })).rejects.toMatchObject({
      kind: "invalid_input",
      field: "query",
    });
    await expect(aneel.searchDatasets({ query: "a".repeat(257) })).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "query",
    });
    await expect(aneel.searchDatasets({ query: "   " })).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "query",
    });
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  it("rejects malformed envelopes and 404 responses as specified", async () => {
    const badFlags: readonly unknown[] = [
      [],
      { success: false, result: {} },
      { success: true, result: null },
      { success: true, result: { records: [] } },
      { success: true, result: { total: "1", records: [] } },
      { success: true, result: { total: 0, records: "bad" } },
    ];
    for (const body of badFlags) {
      vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(reply(200, body));
      await expect(aneel.listTariffFlags(1)).rejects.toMatchObject({ kind: "upstream" });
    }

    vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(reply(404, {}));
    await expect(aneel.searchDatasets({ query: "energia" })).rejects.toMatchObject({
      kind: "not_found",
    });

    vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(
      reply(200, { success: true, result: { count: 0, results: "bad" } }),
    );
    await expect(aneel.searchDatasets({ query: "energia" })).rejects.toMatchObject({
      kind: "upstream",
    });

    vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(
      reply(200, {
        success: true,
        result: {
          count: 1,
          results: [
            {
              id: "id-1",
              name: "n",
              title: "t",
              notes: null,
              organization: "bad",
              num_resources: 0,
              metadata_modified: null,
              license_title: null,
            },
          ],
        },
      }),
    );
    await expect(aneel.searchDatasets({ query: "energia" })).rejects.toMatchObject({
      kind: "upstream",
    });
  });

  it("encodes RFC 3986 special characters in package_search query", async () => {
    const fetchSpy = vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(
      reply(200, {
        success: true,
        result: { count: 0, results: [] },
      }),
    );
    const out = await aneel.searchDatasets({ query: "a!b'c(d)*" });
    expect(out).toEqual({ items: [], hasMore: false });
    expect(String(fetchSpy.mock.calls[0]?.[0])).toContain("q=a%21b%27c%28d%29%2A");
  });
});

describe("aneel arguments and envelope (aneel.R1, R3, R4, R6)", () => {
  afterEach(() => vi.restoreAllMocks());

  const WRONG_PAGE = [0, 1_000_001, 1.5, "1", true];

  it("names the field and the rule of a wrong value, before any request", async () => {
    for (const query of NOT_RECORDS) {
      const got = await refusal(() => aneel.searchDatasets(query as never));
      expect(got).toEqual(["invalid_argument", "query", "aneel.R4", 0]);
    }
    for (const page of WRONG_PAGE) {
      const wanted = ["invalid_argument", "page", "aneel.R1", 0];
      expect(await refusal(() => aneel.listTariffFlags(page as never))).toEqual(wanted);
      const search = { query: "energia", page } as never;
      expect(await refusal(() => aneel.searchDatasets(search))).toEqual(wanted);
    }
  });

  it("refuses a reply whose success is not true, even with a good result", async () => {
    for (const success of ["false", "null", "1", '"true"']) {
      answer(`{"success":${success},"result":{"total":0,"records":[]}}`);
      await expect(aneel.listTariffFlags()).rejects.toMatchObject({ kind: "upstream" });
      answer(`{"success":${success},"result":{"count":0,"results":[]}}`);
      await expect(aneel.searchDatasets({ query: "x" })).rejects.toMatchObject({
        kind: "upstream",
      });
    }
  });

  it("takes a total of 2^53 - 1", async () => {
    answer('{"success":true,"result":{"total":9007199254740991,"records":[]}}');
    expect(await aneel.listTariffFlags()).toEqual({ items: [], hasMore: true });
  });
});
