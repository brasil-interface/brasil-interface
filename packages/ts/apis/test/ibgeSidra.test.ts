import { afterEach, describe, expect, it, vi } from "vitest";
import { BrasilInterfaceApiError, ibgeSidra } from "../src/index.js";
import { answer, NOT_RECORDS, outcome, refusal } from "./calls.js";

const BASE = "http://sidra.test";
const HEADER: Record<string, string> = {
  ["NC"]: "Nível Territorial (Código)",
  ["NN"]: "Nível Territorial",
  ["MC"]: "Unidade de Medida (Código)",
  ["MN"]: "Unidade de Medida",
  ["V"]: "Valor",
  ["D1C"]: "Brasil (Código)",
  ["D1N"]: "Brasil",
  ["D2C"]: "Variável (Código)",
  ["D2N"]: "Variável",
  ["D3C"]: "Ano (Código)",
  ["D3N"]: "Ano",
};

const VALID: ibgeSidra.SidraQuery = {
  table: "1612",
  territoryLevel: "1",
  territory: "all",
  variable: "214",
  period: "2023",
};

function reply(status: number, body: unknown) {
  return vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(
    new Response(typeof body === "string" ? body : JSON.stringify(body), {
      status,
      headers: { "content-type": typeof body === "string" ? "text/plain" : "application/json" },
    }),
  );
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe("ibgeSidra.query validation", () => {
  it("validates query object, keys, required fields, and classifications", async () => {
    await expect(
      ibgeSidra.query(null as unknown as ibgeSidra.SidraQuery, { baseUrl: BASE }),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "query", rule: "ibgeSidra.R1" });
    await expect(
      ibgeSidra.query({ ...VALID, extra: "1" } as unknown as ibgeSidra.SidraQuery, {
        baseUrl: BASE,
      }),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "extra", rule: "C-OPT-1" });
    await expect(
      ibgeSidra.query({ ...VALID, table: 123 as unknown as string }, { baseUrl: BASE }),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "table", rule: "ibgeSidra.R1" });
    await expect(
      ibgeSidra.query({ ...VALID, table: "1".repeat(257) }, { baseUrl: BASE }),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "table", rule: "ibgeSidra.R1" });
    await expect(
      ibgeSidra.query({ ...VALID, table: "   " }, { baseUrl: BASE }),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "table", rule: "ibgeSidra.R1" });
    await expect(
      ibgeSidra.query({ ...VALID, period: "last 0" }, { baseUrl: BASE }),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "period", rule: "ibgeSidra.R2" });
    await expect(
      ibgeSidra.query(
        { ...VALID, classifications: "bad" as unknown as ibgeSidra.SidraClassificationFilter[] },
        { baseUrl: BASE },
      ),
    ).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "classifications",
      rule: "ibgeSidra.R1",
    });
    const tooMany = Array.from({ length: 11 }, (_, i) => ({
      id: String(i + 1),
      categories: "all",
    }));
    await expect(
      ibgeSidra.query({ ...VALID, classifications: tooMany }, { baseUrl: BASE }),
    ).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "classifications",
      rule: "ibgeSidra.R2",
    });
    await expect(
      ibgeSidra.query(
        {
          ...VALID,
          classifications: ["bad" as unknown as ibgeSidra.SidraClassificationFilter],
        },
        { baseUrl: BASE },
      ),
    ).rejects.toMatchObject({
      kind: "invalid_argument",
      field: "classifications",
      rule: "ibgeSidra.R1",
    });
    await expect(
      ibgeSidra.query(
        {
          ...VALID,
          classifications: [
            {
              id: "81",
              categories: "all",
              extra: "x",
            } as unknown as ibgeSidra.SidraClassificationFilter,
          ],
        },
        { baseUrl: BASE },
      ),
    ).rejects.toMatchObject({ kind: "invalid_argument", field: "extra", rule: "C-OPT-1" });
  });
});

describe("ibgeSidra.query responses", () => {
  it("handles null optional fields and sorts D4+ classifications numerically", async () => {
    reply(200, [
      { ...HEADER, ["D10N"]: "Dez", ["D4N"]: "Sexo" },
      {
        ...HEADER,
        ["NC"]: "1",
        ["NN"]: "Brasil",
        ["MC"]: undefined,
        ["MN"]: "",
        ["V"]: "12.50",
        ["D1C"]: "1",
        ["D2C"]: "214",
        ["D3C"]: "2023",
        ["D4C"]: "4",
        ["D4N"]: "Homens",
        ["D10C"]: "1",
        ["D10N"]: "Um",
      },
    ]);
    const [row] = await ibgeSidra.query({ ...VALID, classifications: null }, { baseUrl: BASE });
    expect(row).toMatchObject({
      unitCode: null,
      unitName: null,
      classifications: [
        { classification: "Sexo", code: "4", name: "Homens" },
        { classification: "Dez", code: "1", name: "Um" },
      ],
      value: "12.50",
    });
  });

  it("rejects malformed upstream payloads and non-range letters", async () => {
    for (const body of [
      [],
      [{ ["NC"]: "bad", ["V"]: "Valor" }],
      [{ ...HEADER, ["D4N"]: 123 }],
      [HEADER, "not-an-object"],
      [HEADER, { ...HEADER, ["V"]: "abc" }],
      [HEADER, { ...HEADER, ["V"]: "a" }],
      [HEADER, { ...HEADER, ["V"]: "AB" }],
      [HEADER, { ...HEADER, ["V"]: "toString" }],
      [HEADER, { ...HEADER, ["V"]: "constructor" }],
      [HEADER, { ...HEADER, ["V"]: "valueOf" }],
      [HEADER, { ...HEADER, ["NC"]: 1, ["V"]: "1" }],
      [HEADER, { ...HEADER, ["MC"]: 1, ["V"]: "1" }],
    ]) {
      reply(200, body);
      await expect(ibgeSidra.query(VALID, { baseUrl: BASE })).rejects.toBeInstanceOf(
        BrasilInterfaceApiError,
      );
    }

    reply(200, [HEADER, { ...HEADER, ["V"]: "Z" }]);
    const rows = await ibgeSidra.query(VALID, { baseUrl: BASE });
    expect(rows[0]).toMatchObject({ value: null, status: "range", rangeCode: "Z" });
  });

  it("maps HTTP 400 and 404", async () => {
    reply(400, "Tabela 999999: Tabela inválida");
    await expect(
      ibgeSidra.query({ ...VALID, table: "999999" }, { baseUrl: BASE }),
    ).rejects.toMatchObject({ kind: "invalid_input", field: "query", rule: "ibgeSidra.R6" });
    reply(404, "Not Found");
    await expect(ibgeSidra.query(VALID, { baseUrl: BASE })).rejects.toMatchObject({
      kind: "not_found",
    });
  });
});

describe("the SIDRA grammar of each field (ibgeSidra.R1, R2, R3)", () => {
  const LISTS = ["all", "1", "12,345", "12-345", "1,2-30,45"];
  const BAD_LISTS = ["xall", "allx", "x1", "1x", "1,", ",1", "1;2", "1,x", "last"];
  const DIGITS = { good: ["1", "1612"], bad: ["x12", "12x", "1,2", "all"] };
  const TERRITORY = { good: LISTS, bad: BAD_LISTS };
  const GRAMMAR: Record<string, { good: string[]; bad: string[] }> = {
    table: DIGITS,
    territoryLevel: DIGITS,
    territory: TERRITORY,
    variable: {
      good: ["all", "allxp", "214", "12,345,67"],
      bad: ["xall", "allxpx", "x1", "1x", "1-2", "1,x"],
    },
    period: {
      good: [...LISTS, "last", "first", "last 1", "first 12", "last 305"],
      bad: ["xall", "allx", "x1", "1x", "1;2", "1,x", "last 0", "last 1x", "last  2", "next 2"],
    },
  };

  it.each(Object.entries(GRAMMAR))("takes only the forms of %s", async (field, { good, bad }) => {
    for (const value of good) {
      const urls = answer(JSON.stringify([HEADER]));
      expect(await ibgeSidra.query({ ...VALID, [field]: value })).toEqual([]);
      const q = { ...VALID, [field]: value };
      const path = `/t/${q.table}/n${q.territoryLevel}/${q.territory}/v/${q.variable}/p/${q.period}`;
      expect(urls()).toEqual([`https://apisidra.ibge.gov.br/values${path.replaceAll(" ", "%20")}`]);
    }
    for (const value of bad) {
      const got = await refusal(() => ibgeSidra.query({ ...VALID, [field]: value }));
      expect(got, value).toEqual(["invalid_argument", field, "ibgeSidra.R2", 0]);
    }
    for (const value of [undefined, null, 5, ["1"], " ", "1\ud800", "1".repeat(257)]) {
      const got = await refusal(() => ibgeSidra.query({ ...VALID, [field]: value }));
      expect(got, `${value}`).toEqual(["invalid_argument", field, "ibgeSidra.R1", 0]);
    }
  });

  it("names the wrong field of a classification, and a query that is not a record", async () => {
    const good = { id: "81", categories: "all" };
    for (const [field, { bad }] of Object.entries({ id: DIGITS, categories: TERRITORY })) {
      for (const value of bad) {
        const classifications = [good, { ...good, [field]: value }];
        const got = await refusal(() => ibgeSidra.query({ ...VALID, classifications }));
        expect(got, value).toEqual(["invalid_argument", field, "ibgeSidra.R2", 0]);
      }
    }
    for (const query of NOT_RECORDS) {
      const got = await refusal(() => ibgeSidra.query(query as never));
      expect(got).toEqual(["invalid_argument", "query", "ibgeSidra.R1", 0]);
    }
  });

  it("takes 10 classifications, and sends them in order", async () => {
    const ids = ["9", "8", "7", "6", "5", "4", "3", "2", "1", "10"];
    const urls = answer(JSON.stringify([HEADER]));
    const classifications = ids.map((id) => ({ id, categories: "all" }));
    expect(await ibgeSidra.query({ ...VALID, classifications })).toEqual([]);
    expect(urls()[0]).toMatch(
      new RegExp(`/p/2023${ids.map((id) => `/c${id}/all`).join("")}$`, "u"),
    );
  });
});

describe("the header and the values of a reply (ibgeSidra.R4, R5)", () => {
  const ROW = { ...HEADER, ["V"]: "1" };

  it.each(["x1", "1x", "1.", ".5", "1.5.2", "1,5", "--1", "1e5", ""])(
    "refuses %o in V as upstream",
    async (value) => {
      answer(JSON.stringify([HEADER, { ...ROW, ["V"]: value }]));
      expect(await outcome(() => ibgeSidra.query(VALID))).toMatchObject({ kind: "upstream" });
    },
  );

  it("refuses a header with another NC or another V", async () => {
    for (const wrong of [{ ["NC"]: "NC" }, { ["V"]: "V" }]) {
      answer(JSON.stringify([{ ...HEADER, ...wrong }, ROW]));
      expect(await outcome(() => ibgeSidra.query(VALID))).toMatchObject({ kind: "upstream" });
    }
  });

  it("makes a classification only from a D<number>N key, from 4 up", async () => {
    answer(JSON.stringify([{ ...HEADER, ["XD4N"]: "a", ["D4NX"]: "b", ["D4C"]: "c" }, ROW]));
    expect(await ibgeSidra.query(VALID)).toMatchObject([{ value: "1", classifications: [] }]);
  });
});
