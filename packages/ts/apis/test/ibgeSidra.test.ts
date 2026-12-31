import { afterEach, describe, expect, it, vi } from "vitest";
import { BrasilInterfaceApiError, ibgeSidra } from "../src/index.js";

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
