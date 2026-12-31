import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { describe, expect, it } from "vitest";
import { bcbRates, type BrasilInterfaceApiError } from "../src/index.js";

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
