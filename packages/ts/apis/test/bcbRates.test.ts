import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it, vi } from "vitest";
import { bcbRates, type BrasilInterfaceApiError } from "../src/index.js";
import { answer, NOT_RECORDS, refusal } from "./calls.js";

const HOME_ROW = {
  Mes: "Out-2026",
  Modalidade: "Financiamento imobiliário com taxas de mercado - Prefixado",
  Posicao: 1,
  InstituicaoFinanceira: "BANCO EXEMPLO S.A.",
  TaxaJurosAoMes: 0.95,
  TaxaJurosAoAno: 12.0,
  cnpj8: "00000001",
  anoMes: "2026-10",
};

const DAILY_ROW = {
  InicioPeriodo: "2026-12-01",
  FimPeriodo: "2026-12-07",
  codigoSegmento: null,
  Segmento: "PESSOA FÍSICA",
  codigoModalidade: null,
  Modalidade: "Cheque especial - Prefixado",
  Posicao: 1,
  InstituicaoFinanceira: "BANCO EXEMPLO S.A.",
  TaxaJurosAoMes: 2.5,
  TaxaJurosAoAno: 34.49,
  cnpj8: "00000001",
};

async function withServer(
  status: number,
  body: unknown,
  fn: (baseUrl: string, paths: string[]) => Promise<void>,
): Promise<void> {
  const paths: string[] = [];
  const server = createServer((req, res) => {
    paths.push(req.url ?? "");
    res.writeHead(status, { "content-type": "application/json" });
    res.end(typeof body === "string" ? body : JSON.stringify(body));
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address() as AddressInfo;
  try {
    await fn(`http://127.0.0.1:${port}`, paths);
  } finally {
    await new Promise<void>((resolve, reject) =>
      server.close((err) => (err ? reject(err) : resolve())),
    );
  }
}

async function errorKind(call: Promise<unknown>): Promise<string> {
  try {
    await call;
    return "none";
  } catch (err) {
    return (err as BrasilInterfaceApiError).kind;
  }
}

describe("bcbRates", () => {
  it("validates home-loan and daily queries before any request", async () => {
    const cases: Array<[Promise<unknown>, string]> = [
      [
        bcbRates.listHomeLoanRates("nope" as unknown as bcbRates.HomeLoanRatesQuery),
        "invalid_argument",
      ],
      [bcbRates.listHomeLoanRates({ yearMonth: "2026-13" }), "invalid_argument"],
      [bcbRates.listHomeLoanRates({ yearMonth: "x".repeat(257) }), "invalid_argument"],
      [bcbRates.listHomeLoanRates({ yearMonth: "   " }), "invalid_argument"],
      [bcbRates.listHomeLoanRates({ yearMonth: "2026-10", modality: "   " }), "invalid_argument"],
      [
        bcbRates.listHomeLoanRates({
          yearMonth: "2026-10",
          extra: "x",
        } as unknown as bcbRates.HomeLoanRatesQuery),
        "invalid_argument",
      ],
      [bcbRates.listHomeLoanRates({ yearMonth: "2026-10", page: 0 }), "invalid_argument"],
      [bcbRates.listHomeLoanRates({ yearMonth: "2026-10", page: 10_000_001 }), "invalid_argument"],
      [bcbRates.listHomeLoanRates({ yearMonth: 123 as unknown as string }), "invalid_input"],
      [bcbRates.listDailyRates({ startDate: "2026-02-30" }), "invalid_argument"],
      [bcbRates.listDailyRates({ startDate: "not-a-date" }), "invalid_argument"],
      [bcbRates.listDailyRates({ startDate: "2026-12-01", segment: "   " }), "invalid_argument"],
      [bcbRates.listDailyRates({ startDate: "2026-12-01", modality: "   " }), "invalid_argument"],
      [bcbRates.listDailyRates({ startDate: "2026-12-01", page: 1.5 }), "invalid_argument"],
    ];
    const got = await Promise.all(cases.map(([call]) => errorKind(call)));
    expect(got).toEqual(cases.map(([, want]) => want));
  });

  it("handles home-loan pagination, quotes, 404, and bad shapes", async () => {
    const rows = Array.from({ length: 101 }, (_, i) => ({ ...HOME_ROW, Posicao: i + 1 }));
    await withServer(200, { value: rows }, async (baseUrl, paths) => {
      const page = await bcbRates.listHomeLoanRates(
        { yearMonth: "2026-10", modality: "Banco's Test", page: 2 },
        { baseUrl },
      );
      expect(page.hasMore).toBe(true);
      expect(page.items).toHaveLength(100);
      expect(page.items[0]?.ratePerYear).toBe("12");
      expect(paths[0]).toContain("Banco%27%27s%20Test");
      expect(paths[0]).toContain("$top=101&$skip=100");
    });

    await withServer(404, {}, async (baseUrl) => {
      expect(
        await errorKind(bcbRates.listHomeLoanRates({ yearMonth: "2026-10" }, { baseUrl })),
      ).toBe("not_found");
    });

    await withServer(200, { notValue: [] }, async (baseUrl) => {
      expect(
        await errorKind(bcbRates.listHomeLoanRates({ yearMonth: "2026-10" }, { baseUrl })),
      ).toBe("upstream");
    });

    await withServer(200, { value: [{ ...HOME_ROW, Posicao: -1 }] }, async (baseUrl) => {
      expect(
        await errorKind(bcbRates.listHomeLoanRates({ yearMonth: "2026-10" }, { baseUrl })),
      ).toBe("upstream");
    });
  });

  it("handles daily rates filtering, pagination, and daily periods", async () => {
    const rows = Array.from({ length: 101 }, (_, i) => ({ ...DAILY_ROW, Posicao: i + 1 }));
    await withServer(200, { value: rows }, async (baseUrl, paths) => {
      const page = await bcbRates.listDailyRates(
        {
          startDate: "2026-12-01",
          segment: "PESSOA FÍSICA",
          modality: "Cheque especial - Prefixado",
          page: 1,
        },
        { baseUrl },
      );
      expect(page.hasMore).toBe(true);
      expect(page.items).toHaveLength(100);
      expect(page.items[0]?.segment).toBe("PESSOA FÍSICA");
      expect(paths[0]).toContain("InicioPeriodo%20eq%20%272026-12-01%27");
      expect(paths[0]).toContain("Segmento%20eq%20%27PESSOA%20F%C3%8DSICA%27");
    });

    await withServer(
      200,
      { value: [{ inicioPeriodo: "2026-12-08", fimPeriodo: "2026-12-14", tipoModalidade: "D" }] },
      async (baseUrl, paths) => {
        const periods = await bcbRates.listDailyPeriods({ baseUrl });
        expect(periods).toEqual([{ startDate: "2026-12-08", endDate: "2026-12-14" }]);
        expect(paths[0]).toContain("tipoModalidade%20eq%20%27D%27");
      },
    );
  });
});

describe("the two rate lists (bcbRates.R1 to R5, R9, R10)", () => {
  afterEach(() => vi.restoreAllMocks());

  const WRONG_PAGE = [0, 10_000_001, 1.5, "1", true];
  const MONTH = { yearMonth: "2026-10" };
  const DAY = { startDate: "2026-12-01" };
  const LISTS = [
    ["listHomeLoanRates", MONTH, HOME_ROW, "yearMonth", "bcbRates.R1"],
    ["listDailyRates", DAY, DAILY_ROW, "startDate", "bcbRates.R9"],
  ] as const;

  it.each(LISTS)(
    "%s names the field and rule of a wrong value",
    async (...[name, good, , field, rule]) => {
      function run(query: unknown): () => Promise<unknown> {
        return () => bcbRates[name](query as never);
      }
      for (const query of NOT_RECORDS) {
        const got = await refusal(run(query));
        expect(got).toEqual(["invalid_argument", "query", "bcbRates.R1", 0]);
      }
      const { [field]: text } = { ...MONTH, ...DAY };
      for (const value of [`x${text}`, `${text}x`, `${text}-01`, "2026-00", "2026-13", " "]) {
        const got = await refusal(run({ [field]: value }));
        expect(got, value).toEqual(["invalid_argument", field, rule, 0]);
      }
      for (const value of [undefined, null, 5, [text], "2026\ud800"]) {
        const got = await refusal(run({ [field]: value }));
        expect(got, `${value}`).toEqual(["invalid_input", field, rule, 0]);
      }
      for (const page of WRONG_PAGE) {
        const got = await refusal(run({ ...good, page }));
        expect(got, `${page}`).toEqual(["invalid_argument", "page", "bcbRates.R3", 0]);
      }
    },
  );

  it.each(LISTS)("%s has no next page when exactly 100 rows come", async (name, good, row) => {
    for (const [count, hasMore] of [
      [99, false],
      [100, false],
      [101, true],
    ] as const) {
      answer(JSON.stringify({ value: Array.from({ length: count }, () => row) }));
      const page = await bcbRates[name](good as never);
      expect([page.items.length, page.hasMore]).toEqual([Math.min(count, 100), hasMore]);
    }
  });

  it.each(LISTS)("%s reads null as not given, and encodes a modality", async (name, good) => {
    const urls = answer('{"value":[]}');
    await bcbRates[name]({ ...good, modality: null, page: null } as never);
    await bcbRates[name](good as never);
    expect(urls()[0]).toBe(urls()[1]);
    await bcbRates[name]({ ...good, modality: " a*(b)'s " } as never);
    expect(urls()[2]).toContain("Modalidade%20eq%20%27a%2A%28b%29%27%27s%27&$top=101&$skip=0");
  });
});
