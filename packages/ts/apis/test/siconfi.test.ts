import { afterEach, describe, expect, it, vi } from "vitest";
import { siconfi } from "../src/index.js";

function replyWith(body: string, status = 200): void {
  vi.spyOn(globalThis, "fetch").mockImplementation(async () => new Response(body, { status }));
}

describe("siconfi", () => {
  afterEach(() => vi.restoreAllMocks());

  it("refuses invalid arguments, powers, annexes and options before any request", async () => {
    const spy = vi.spyOn(globalThis, "fetch");
    await expect(siconfi.getRreo(2024.5, 1, 35)).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      siconfi.getRreo(2024, 1, 35, { statementType: "bad" as "standard" }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R4" });
    await expect(siconfi.getRreo(2024, 1, 35, { annex: "a".repeat(257) })).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "siconfi.R7",
    });
    await expect(siconfi.getRreo(2024, 1, 35, { annex: "a\uD800" })).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "siconfi.R7",
    });
    await expect(siconfi.getRreo(2024, 1, 35, { annex: "   " })).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "siconfi.R7",
    });
    await expect(siconfi.getRgf(2024, 1, 35, "E".repeat(257))).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "siconfi.R5",
    });
    await expect(siconfi.getRgf(2024, 1, 35, "E\uD800")).rejects.toMatchObject({
      kind: "invalid_input",
      rule: "siconfi.R5",
    });
    await expect(siconfi.getRgf(2024, 1, 35, "EE")).rejects.toMatchObject({
      kind: "invalid_argument",
      rule: "siconfi.R5",
    });
    await expect(
      siconfi.getRgf(2024, 3, 35, "E", { periodicity: "semestral" }),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "siconfi.R5" });
    await expect(
      siconfi.getRreo(2024, 1, 35, "bad" as unknown as Parameters<typeof siconfi.getRreo>[3]),
    ).rejects.toMatchObject({ kind: "invalid_argument", rule: "C-OPT-1" });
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
    const dca = await siconfi.getDca(2023, 35, { annex: "DCA-Anexo I-AB!" });
    expect(dca).toHaveLength(1);
    expect(String(spy.mock.calls[0]?.[0])).toContain("no_anexo=DCA-Anexo%20I-AB%21");

    vi.spyOn(globalThis, "fetch").mockImplementation(() =>
      Promise.resolve(
        new Response(
          '{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S","instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E","populacao":1,"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":-1.5}],"hasMore":false}',
        ),
      ),
    );
    const rgf = await siconfi.getRgf(2024, 1, 4_305_371, "e", {
      periodicity: "semestral",
      statementType: "simplified",
      annex: "RGF-Anexo 01",
    });
    expect(rgf).toHaveLength(1);
  });
});
