import { afterEach, describe, expect, it, vi } from "vitest";
import { pncp } from "../src/index.js";
import { answer, NOT_RECORDS, outcome, refusal } from "./calls.js";

const SAMPLE_TENDER = {
  numeroControlePNCP: "11222333000181-1-000001/2026",
  numeroCompra: "PE-001",
  anoCompra: 2026,
  processo: "PROC-001/2026",
  situacaoCompraNome: "Divulgada no PNCP",
  orgaoEntidade: { cnpj: "11222333000181", razaoSocial: "PREFEITURA EXEMPLO" },
  unidadeOrgao: {
    municipioNome: "Vila Exemplo",
    nomeUnidade: "SECRETARIA EXEMPLO",
    ufSigla: "SP",
  },
  modalidadeId: 6,
  modalidadeNome: "Pregão - Eletrônico",
  objetoCompra: "Material de escritório.",
  valorTotalEstimado: 100.5,
  dataPublicacaoPncp: "2026-12-01T09:00:00",
};

function reply(status: number, body?: unknown): Response {
  if (status === 204) {
    return new Response(null, { status });
  }
  return new Response(typeof body === "string" ? body : JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("pncp.listTenders", () => {
  it("parses page 1 and handles missing optional fields", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        reply(200, {
          data: [
            SAMPLE_TENDER,
            {
              ...SAMPLE_TENDER,
              processo: undefined,
              valorTotalEstimado: undefined,
            },
          ],
          numeroPagina: 1,
          paginasRestantes: 1,
          totalPaginas: 2,
        }),
      ),
    );
    const page = await pncp.listTenders({
      startDate: "2026-12-01",
      endDate: "2026-12-02",
      modality: 6,
      page: null,
    });
    expect(page.hasMore).toBe(true);
    expect(page.items).toHaveLength(2);
    expect(page.items[0]?.estimatedTotal).toBe("100.5");
    expect(page.items[1]?.process).toBeNull();
    expect(page.items[1]?.estimatedTotal).toBeNull();
  });

  it("handles 204 empty response and fallback hasMore", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => reply(204)),
    );
    await expect(
      pncp.listTenders({ startDate: "2099-01-01", endDate: "2099-01-02", modality: 6 }),
    ).resolves.toEqual({ items: [], hasMore: false });

    vi.stubGlobal(
      "fetch",
      vi.fn(async () => reply(200, { data: [], numeroPagina: 2, totalPaginas: 2 })),
    );
    await expect(
      pncp.listTenders({ startDate: "2026-12-01", endDate: "2026-12-02", modality: 6, page: 2 }),
    ).resolves.toEqual({ items: [], hasMore: false });
  });

  it("rejects bad query shapes, dates, and ranges before requesting", async () => {
    const spy = vi.fn();
    vi.stubGlobal("fetch", spy);
    await expect(pncp.listTenders(null as never)).rejects.toMatchObject({
      kind: "invalid_argument",
    });
    await expect(
      pncp.listTenders({ startDate: 123 as never, endDate: "2026-12-02", modality: 6 }),
    ).rejects.toMatchObject({ kind: "invalid_argument" });
    await expect(
      pncp.listTenders({ startDate: "bad", endDate: "2026-12-02", modality: 6 }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      pncp.listTenders({ startDate: "2026-02-30", endDate: "2026-03-01", modality: 6 }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      pncp.listTenders({ startDate: "2026-12-05", endDate: "2026-12-01", modality: 6 }),
    ).rejects.toMatchObject({ kind: "invalid_argument" });
    await expect(
      pncp.listTenders({ startDate: "2026-12-01", endDate: "2026-12-02", modality: 0 }),
    ).rejects.toMatchObject({ kind: "invalid_argument" });
    await expect(
      pncp.listTenders({ startDate: "2026-12-01", endDate: "2026-12-02", modality: 6, page: 0 }),
    ).rejects.toMatchObject({ kind: "invalid_argument" });
    expect(spy).not.toHaveBeenCalled();
  });

  it("rejects malformed upstream bodies", async () => {
    const badBodies: unknown[] = [
      "not-json",
      { data: ["not-object"], numeroPagina: 1, paginasRestantes: 0, totalPaginas: 1 },
      { data: [SAMPLE_TENDER] },
      {
        data: [{ ...SAMPLE_TENDER, anoCompra: "2026" }],
        numeroPagina: 1,
        paginasRestantes: 0,
        totalPaginas: 1,
      },
      {
        data: [{ ...SAMPLE_TENDER, anoCompra: 1.5 }],
        numeroPagina: 1,
        paginasRestantes: 0,
        totalPaginas: 1,
      },
      JSON.stringify({
        data: [SAMPLE_TENDER],
        numeroPagina: 1,
        paginasRestantes: 0,
        totalPaginas: 1,
      }).replace('"anoCompra":2026', '"anoCompra":9007199254740993'),
    ];
    for (const body of badBodies) {
      vi.stubGlobal(
        "fetch",
        vi.fn(async () => reply(200, body)),
      );
      await expect(
        pncp.listTenders({ startDate: "2026-12-01", endDate: "2026-12-02", modality: 6 }),
      ).rejects.toMatchObject({ kind: "upstream" });
    }
  });
});

describe("pncp.getOrgan", () => {
  it("normalizes formatted CNPJ, handles missing optionals and 404", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        reply(200, {
          cnpj: "11222333000181",
          razaoSocial: "PREFEITURA EXEMPLO",
          statusAtivo: true,
          validado: false,
        }),
      ),
    );
    await expect(pncp.getOrgan(" 11.222.333/0001-81 ")).resolves.toEqual({
      cnpj: "11222333000181",
      legalName: "PREFEITURA EXEMPLO",
      tradeName: null,
      legalNatureCode: null,
      legalNature: null,
      sphere: null,
      power: null,
      status: null,
      active: true,
      validated: false,
    });

    vi.stubGlobal(
      "fetch",
      vi.fn(async () => reply(404, {})),
    );
    await expect(pncp.getOrgan("11444777000161")).resolves.toBeNull();
  });

  it("rejects bad CNPJ inputs and malformed bodies", async () => {
    const spy = vi.fn();
    vi.stubGlobal("fetch", spy);
    await expect(pncp.getOrgan("1".repeat(257))).rejects.toMatchObject({
      kind: "invalid_argument",
    });
    await expect(pncp.getOrgan("123")).rejects.toMatchObject({ kind: "invalid_argument" });
    await expect(pncp.getOrgan(123 as never)).rejects.toMatchObject({ kind: "invalid_input" });
    expect(spy).not.toHaveBeenCalled();

    vi.stubGlobal(
      "fetch",
      vi.fn(async () => reply(200, "nope")),
    );
    await expect(pncp.getOrgan("11222333000181")).rejects.toMatchObject({ kind: "upstream" });

    vi.stubGlobal(
      "fetch",
      vi.fn(async () =>
        reply(200, {
          cnpj: "11222333000181",
          razaoSocial: "X",
          statusAtivo: "yes",
          validado: true,
        }),
      ),
    );
    await expect(pncp.getOrgan("11222333000181")).rejects.toMatchObject({ kind: "upstream" });
  });
});

describe("pncp arguments (pncp.R2, R5)", () => {
  const QUERY = { startDate: "2026-12-01", endDate: "2026-12-02", modality: 6 };
  const BAD_DATES = ["", "x2026-12-01", "2026-12-01x", "2026-02-30", "20261201"];
  const BAD_INTS = [0, -1, 1.5, "6", true, Number.NaN];
  const BAD: [string, string, readonly unknown[]][] = [
    ["invalid_argument", "startDate", [undefined, null, 20_261_201, ["2026-12-01"]]],
    ["invalid_argument", "endDate", [undefined, null, 20_261_202, ["2026-12-02"], "2026-11-30"]],
    ["invalid_input", "startDate", BAD_DATES],
    ["invalid_input", "endDate", BAD_DATES],
    ["invalid_argument", "modality", [undefined, null, 10_000, ...BAD_INTS]],
    ["invalid_argument", "page", [2 ** 53, ...BAD_INTS]],
  ];

  it.each(BAD)("gives %s for a wrong %s, before any request", async (kind, field, values) => {
    for (const value of values) {
      const got = await refusal(() => pncp.listTenders({ ...QUERY, [field]: value }));
      expect(got, `${value}`).toEqual([kind, field, "pncp.R2", 0]);
    }
  });

  it("refuses a query that is not a record", async () => {
    for (const query of NOT_RECORDS) {
      const got = await refusal(() => pncp.listTenders(query as never));
      expect(got).toEqual(["invalid_argument", "query", "pncp.R2", 0]);
    }
  });

  it("refuses a CNPJ with text before or after it", async () => {
    for (const cnpj of ["x11222333000181", "112223330001811", "11222333000181x"]) {
      const got = await refusal(() => pncp.getOrgan(cnpj));
      expect(got, cnpj).toEqual(["invalid_argument", "cnpj", "pncp.R5", 0]);
    }
  });

  it("says there are more pages by paginasRestantes alone, else by the page numbers (pncp.R4)", async () => {
    const replies: [string, boolean | undefined][] = [
      ['"paginasRestantes":1', true],
      ['"paginasRestantes":0', false],
      ['"paginasRestantes":0,"numeroPagina":1,"totalPaginas":2', false],
      ['"numeroPagina":1,"totalPaginas":2', true],
      ['"numeroPagina":2,"totalPaginas":2', false],
      ['"numeroPagina":1', undefined],
      ['"totalPaginas":2', undefined],
      ['"paginasRestantes":1e0', undefined],
      ['"paginasRestantes":"1"', undefined],
    ];
    for (const [fields, hasMore] of replies) {
      answer(`{"data":[],${fields}}`);
      expect(await outcome(() => pncp.listTenders(QUERY)), fields).toMatchObject(
        hasMore === undefined ? { kind: "upstream" } : { returned: { items: [], hasMore } },
      );
    }
  });
});
