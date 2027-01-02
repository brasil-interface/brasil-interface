import { afterEach, describe, expect, it, vi } from "vitest";
import { siconfi } from "../src/index.js";
import { answer, MESSAGE, NOT_RECORDS, outcome, refusal } from "./calls.js";

function replyWith(body: string, status = 200): void {
  vi.spyOn(globalThis, "fetch").mockImplementation(async () => new Response(body, { status }));
}

describe("siconfi", () => {
  afterEach(() => vi.restoreAllMocks());

  it("refuses invalid query records, powers, annexes and options before any request", async () => {
    const spy = vi.spyOn(globalThis, "fetch");
    await expect(siconfi.getRreo("bad" as unknown as siconfi.RreoQuery)).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "siconfi.R4",
    });
    await expect(
      siconfi.getRreo({
        year: 2024,
        period: 1,
        entityCode: 35,
        extra: 1,
      } as unknown as siconfi.RreoQuery),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "C-OPT-1" });
    await expect(
      siconfi.getRreo({ year: 2024.5, period: 1, entityCode: 35 }),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      siconfi.getRreo({
        year: 2024,
        period: 1,
        entityCode: 35,
        statementType: "bad" as "standard",
      }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R4" });
    await expect(
      siconfi.getRreo({ year: 2024, period: 1, entityCode: 35, annex: "a".repeat(257) }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R7" });
    await expect(
      siconfi.getRreo({ year: 2024, period: 1, entityCode: 35, annex: "a\uD800" }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R7" });
    await expect(
      siconfi.getRreo({ year: 2024, period: 1, entityCode: 35, annex: "   " }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R7" });
    await expect(
      siconfi.getRgf({ year: 2024, period: 1, entityCode: 35, power: "E".repeat(257) }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R5" });
    await expect(
      siconfi.getRgf({ year: 2024, period: 1, entityCode: 35, power: "E\uD800" }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R5" });
    await expect(
      siconfi.getRgf({ year: 2024, period: 1, entityCode: 35, power: "EE" }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R5" });
    await expect(
      siconfi.getRgf({
        year: 2024,
        period: 3,
        entityCode: 35,
        power: "E",
        periodicity: "semestral",
      }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R5" });
    expect(spy).not.toHaveBeenCalled();
  });

  it("checks pagination, annex encoding, non-object replies and integer overflow", async () => {
    replyWith("[]");
    await expect(siconfi.listEntities()).rejects.toMatchObject({
      kind: "upstream",
      rule: "siconfi.R2",
    });

    replyWith('{"items":[{}],"hasMore":true}');
    await expect(siconfi.listEntities()).rejects.toMatchObject({
      kind: "upstream",
      rule: "siconfi.R2",
    });

    replyWith(
      '{"items":[{"cod_ibge":9007199254740992,"ente":"X","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false}',
    );
    await expect(siconfi.listEntities()).rejects.toMatchObject({
      kind: "upstream",
      rule: "C-ERR-2",
    });

    const spy = vi
      .spyOn(globalThis, "fetch")
      .mockReset()
      .mockImplementation(() =>
        Promise.resolve(
          new Response(
            '{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"DCA-Anexo I-AB","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":0,"populacao":1}],"hasMore":false}',
          ),
        ),
      );
    const dca = await siconfi.getDca({ year: 2023, entityCode: 35, annex: "DCA-Anexo I-AB!" });
    expect(dca).toHaveLength(1);
    expect(String(spy.mock.calls[0]?.[0])).toContain("no_anexo=DCA-Anexo%20I-AB%21");

    vi.spyOn(globalThis, "fetch").mockImplementation(() =>
      Promise.resolve(
        new Response(
          '{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S","instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E","populacao":1,"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":-1.5}],"hasMore":false}',
        ),
      ),
    );
    const rgf = await siconfi.getRgf({
      year: 2024,
      period: 1,
      entityCode: 4_305_371,
      power: "e",
      periodicity: "semestral",
      statementType: "simplified",
      annex: "RGF-Anexo 01",
    });
    expect(rgf).toHaveLength(1);
  });
});

describe("siconfi queries (siconfi.R4 to R7)", () => {
  afterEach(() => vi.restoreAllMocks());

  const RREO = { year: 2024, period: 1, entityCode: 35 };
  const RGF = { ...RREO, power: "E" };
  const DCA = { year: 2024, entityCode: 35 };
  const WRONG_YEAR = { year: [0, 10_000, 1.5, "2024", null] };
  const WRONG_ENTITY = { entityCode: [0, 10_000_000, 1.5, "35", null] };
  const WRONG_TYPE = { statementType: ["", "STANDARD", 1, ["standard"]] };

  it.each([
    [
      "getRreo",
      "siconfi.R4",
      RREO,
      { ...WRONG_YEAR, period: [0, 7, 1.5, "1"], ...WRONG_ENTITY, ...WRONG_TYPE },
    ],
    [
      "getRgf",
      "siconfi.R5",
      RGF,
      {
        ...WRONG_YEAR,
        period: [0, 4, 1.5, "1"],
        ...WRONG_ENTITY,
        ...WRONG_TYPE,
        periodicity: ["", "Q", 1, ["semestral"]],
        power: ["", "X", "EE", 5, null, "E\ud800"],
      },
    ],
    ["getDca", "siconfi.R6", DCA, { ...WRONG_YEAR, ...WRONG_ENTITY }],
  ] as const)(
    "%s names the field and the rule %s of a wrong value, before any request",
    async (name, rule, good, wrong) => {
      function run(query: unknown): () => Promise<unknown> {
        return () => siconfi[name](query as never);
      }
      for (const query of NOT_RECORDS) {
        expect(await refusal(run(query))).toEqual(["invalid_argument", "query", rule, 0]);
      }
      for (const [field, values] of Object.entries(wrong)) {
        for (const value of values as readonly unknown[]) {
          const whole = ["year", "period", "entityCode"].includes(field);
          const kind = whole && !Number.isInteger(value) ? "invalid_input" : "invalid_argument";
          const got = await refusal(run({ ...good, [field]: value }));
          expect(got, `${field} ${value}`).toEqual([kind, field, rule, 0]);
        }
      }
      for (const annex of [5, ["x"], " ", "a\ud800", "a".repeat(257)]) {
        const got = await refusal(run({ ...good, annex }));
        expect(got, `${annex}`).toEqual(["invalid_argument", "annex", "siconfi.R7", 0]);
      }
    },
  );

  const PAGE = '{"items":[],"hasMore":false}';
  const STANDARD = "co_tipo_demonstrativo=RREO&id_ente=35";

  it.each([
    [{ statementType: null, annex: null }, STANDARD],
    [{ statementType: "standard" }, STANDARD],
    [{ statementType: "simplified" }, "co_tipo_demonstrativo=RREO%20Simplificado&id_ente=35"],
    [{ annex: " a*(b) " }, `${STANDARD}&no_anexo=a%2A%28b%29`],
  ] as const)("getRreo reads %j, and null as not given", async (extra, end) => {
    const urls = answer(PAGE);
    expect(await siconfi.getRreo({ ...RREO, ...extra })).toEqual([]);
    expect(urls()[0]?.split("?")[1]).toBe(`an_exercicio=2024&nr_periodo=1&${end}`);
  });

  it("getRgf takes each of the five powers, in either case (siconfi.R5)", async () => {
    for (const power of ["E", "L", "J", "M", "D", "e", "l", "j", "m", "d"]) {
      const urls = answer(PAGE);
      expect(await siconfi.getRgf({ ...RGF, power, periodicity: null })).toEqual([]);
      expect(urls()[0]).toContain(
        `in_periodicidade=Q&nr_periodo=1&co_tipo_demonstrativo=RGF&co_poder=${power.toUpperCase()}&`,
      );
    }
  });

  it("reads 20 pages and no more (siconfi.R2)", async () => {
    const row = JSON.stringify({ ente: "X" });
    const urls = answer(`{"items":[${row}],"hasMore":true}`);
    expect(await outcome(() => siconfi.listEntities())).toMatchObject({
      kind: "upstream",
      rule: "siconfi.R2",
      message: expect.stringMatching(MESSAGE) as unknown,
    });
    expect(urls()).toHaveLength(20);
  });
});
