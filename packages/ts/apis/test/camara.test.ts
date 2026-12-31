import { afterEach, describe, expect, it, vi } from "vitest";
import * as camara from "../src/domains/camara.js";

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
