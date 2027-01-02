import { afterEach, describe, expect, it, vi } from "vitest";
import * as camara from "../src/domains/camara.js";
import { answer, refusal } from "./calls.js";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

const DEPUTY_STATUS = {
  nome: "Albuquerque",
  siglaPartido: "REPUBLICANOS",
  siglaUf: "RR",
  idLegislatura: 57,
  situacao: "Exercício",
  email: "dep@camara.leg.br",
  urlFoto: null,
  gabinete: null,
};

const DEPUTY = {
  id: 220_538,
  nomeCivil: "Nome",
  ultimoStatus: DEPUTY_STATUS,
  escolaridade: null,
  ufNascimento: null,
  municipioNascimento: null,
  urlWebsite: null,
};

const BILL = {
  id: 2_196_833,
  siglaTipo: "PEC",
  codTipo: 136,
  numero: 45,
  ano: 2019,
  ementa: "Ementa",
  dataApresentacao: null,
  descricaoTipo: null,
  ementaDetalhada: null,
  keywords: null,
  statusProposicao: null,
  urlInteiroTeor: null,
};

afterEach(() => {
  vi.restoreAllMocks();
});

describe("camara malformed replies and nullable objects", () => {
  it("handles missing/non-object envelopes and nullable objects", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch");
    fetchMock
      .mockResolvedValueOnce(new Response("null", { status: 200 }))
      .mockResolvedValueOnce(new Response("[]", { status: 200 }))
      .mockResolvedValueOnce(new Response("{}", { status: 200 }));
    await expect(camara.listDeputies("RR")).rejects.toMatchObject({ kind: "upstream" });
    await expect(camara.listDeputies("RR")).rejects.toMatchObject({ kind: "upstream" });
    await expect(camara.listDeputies("RR")).rejects.toMatchObject({ kind: "upstream" });

    fetchMock.mockResolvedValueOnce(json({ dados: DEPUTY }));
    const dep = await camara.getDeputy(220_538);
    expect(dep?.email).toBe("dep@camara.leg.br");

    fetchMock.mockResolvedValueOnce(json({ dados: BILL }));
    const bill = await camara.getBill(2_196_833);
    expect(bill?.status).toBeNull();
    expect(bill?.statusBody).toBeNull();
  });

  it("rejects missing keys, wrong object types, and out-of-range ints", async () => {
    const fetchMock = vi.spyOn(globalThis, "fetch");
    const bads = [
      { dados: { ...DEPUTY, ultimoStatus: undefined } },
      { dados: { ...DEPUTY, ultimoStatus: null } },
      { dados: { ...DEPUTY, ultimoStatus: [] } },
      { dados: { ...DEPUTY, ultimoStatus: { ...DEPUTY_STATUS, gabinete: undefined } } },
      { dados: { ...DEPUTY, ultimoStatus: { ...DEPUTY_STATUS, gabinete: [] } } },
      { dados: [{ id: undefined }] },
      { dados: [{ id: 0 }] },
      { dados: [{ ...BILL, id: undefined }] },
    ];
    await Promise.all(
      bads.map(async (body) => {
        fetchMock.mockResolvedValueOnce(new Response(JSON.stringify(body), { status: 200 }));
        const call = Array.isArray(body.dados)
          ? camara.listDeputies("RR")
          : camara.getDeputy(220_538);
        await expect(call).rejects.toMatchObject({ kind: "upstream" });
      }),
    );
    await expect(camara.listBills("PL", 2024, "1" as unknown as number)).rejects.toMatchObject({
      kind: "invalid_input",
    });
    for (const badPage of [1.5, Number.NaN, Number.POSITIVE_INFINITY]) {
      await expect(camara.listBills("PL", 2024, badPage)).rejects.toMatchObject({
        kind: "invalid_input",
      });
    }
    await expect(camara.listBills("PL", 2024, 9_007_199_254_740_992)).rejects.toMatchObject({
      kind: "invalid_argument",
    });
  });
});

describe("camara arguments (camara.R2, R3)", () => {
  const BAD_INT = "invalid_argument";
  const TYPES = ["", "1PEC", "PEC1", "P EC", "A".repeat(11), "PÉC", "A".repeat(257)];

  it.each([
    ["deputyId", "camara.R2", BAD_INT, [0, -1, 1.5, "1", null, 2 ** 53]],
    ["billId", "camara.R2", BAD_INT, [0, -1, 1.5, "1", null, 2 ** 53]],
    ["year", "camara.R3", BAD_INT, [1899, 2200, 2023.5, "2023", null]],
    ["page", "camara.R3", BAD_INT, [0, -1, 2 ** 53]],
    ["page", "camara.R3", "invalid_input", [1.5, "1", true, null]],
    ["billType", "camara.R3", BAD_INT, TYPES],
    ["billType", "camara.R3", "invalid_input", [5, null, ["PEC"], "PEC\ud800"]],
  ] as const)("names the field %s and the rule %s, as %s", async (field, rule, kind, values) => {
    for (const value of values) {
      const given = { billType: "PEC", year: 2023, page: 1, [field]: value } as never;
      const { billType, year, page } = given;
      const got = await refusal(() => {
        if (field === "deputyId") {
          return camara.getDeputy(value as never);
        }
        return field === "billId"
          ? camara.getBill(value as never)
          : camara.listBills(billType, year, page);
      });
      expect(got, `${value}`).toEqual([kind, field, rule, 0]);
    }
  });
});

describe("the email of a deputy (camara.R6)", () => {
  it.each([
    ["a@x.br", { email: "b@x.br" }, "a@x.br"],
    [null, { email: "b@x.br" }, "b@x.br"],
    [null, { email: null }, null],
    [null, null, null],
  ])("is %j with the office %j: %j", async (email, gabinete, wanted) => {
    const ultimoStatus = { ...DEPUTY_STATUS, email, gabinete };
    answer(JSON.stringify({ dados: { ...DEPUTY, ultimoStatus } }));
    expect(await camara.getDeputy(1)).toMatchObject({ email: wanted });
  });
});

describe("the ids and counts of camara (camara.R5, R7)", () => {
  it("takes an id from 1 and any other count from 0", async () => {
    const counts = { codTipo: 0, numero: 0, ano: 0 };
    answer(JSON.stringify({ dados: { ...BILL, ...counts, id: 1 } }));
    expect(await camara.getBill(1)).toMatchObject({ id: 1, typeCode: 0, number: 0, year: 0 });
    answer(JSON.stringify({ dados: { ...BILL, id: 0 } }));
    await expect(camara.getBill(1)).rejects.toMatchObject({ kind: "upstream" });
  });
});
