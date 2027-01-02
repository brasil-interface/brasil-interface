import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it, vi } from "vitest";
import * as tcu from "../src/domains/tcu.js";
import { answer, recording, refusal } from "./calls.js";

/** A loopback server that replies with a fixed JSON payload and records each request. */
async function serve(body: string): Promise<{
  baseUrl: string;
  seen: { method: string; contentType: string; body: string }[];
  close: () => void;
}> {
  const seen: { method: string; contentType: string; body: string }[] = [];
  const server = createServer((request, response) => {
    const chunks: Buffer[] = [];
    request.on("data", (chunk: Buffer) => {
      chunks.push(chunk);
    });
    request.on("end", () => {
      seen.push({
        method: request.method ?? "",
        contentType: request.headers["content-type"] ?? "",
        body: Buffer.concat(chunks).toString("utf8"),
      });
      response.writeHead(200, { "content-type": "application/json" });
      response.end(body);
    });
  });
  await new Promise<void>((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });
  const { port } = server.address() as AddressInfo;
  return {
    baseUrl: `http://127.0.0.1:${port}`,
    seen,
    close: () => {
      server.close();
      server.closeAllConnections();
    },
  };
}

describe("tcu edge cases (tcu.R3, R6, R7)", () => {
  it("rejects a non-array rulings body as upstream", async () => {
    const { baseUrl, close } = await serve("{}");
    try {
      await expect(tcu.listRulings(0, 1, { baseUrl })).rejects.toMatchObject({ kind: "upstream" });
    } finally {
      close();
    }
  });

  it("rejects a ruling date outside DD/MM/YYYY as upstream", async () => {
    const row = JSON.stringify([
      {
        key: "ACORDAO-1",
        tipo: "ACÓRDÃO",
        anoAcordao: "2026",
        titulo: "T",
        numeroAcordao: "1",
        numeroAta: "1/2026",
        colegiado: "Plenário",
        dataSessao: "2026-12-02",
        relator: "R",
        situacao: "OFICIALIZADO",
        sumario: null,
        urlArquivo: null,
        urlArquivoPdf: null,
        urlAcordao: null,
      },
    ]);
    const { baseUrl, close } = await serve(row);
    try {
      await expect(tcu.listRulings(0, 1, { baseUrl })).rejects.toMatchObject({ kind: "upstream" });
    } finally {
      close();
    }
  });

  it("sends POST {} with JSON content-type and rejects a non-array body as upstream", async () => {
    const { baseUrl, seen, close } = await serve("{}");
    try {
      await expect(tcu.listDebarredCompanies({ baseUrl })).rejects.toMatchObject({
        kind: "upstream",
      });
      expect(seen).toEqual([{ method: "POST", contentType: "application/json", body: "{}" }]);
    } finally {
      close();
    }
  });
});

describe("tcu arguments and dates (tcu.R1, R2, R3)", () => {
  afterEach(() => vi.restoreAllMocks());

  it.each([
    ["offset", "tcu.R1", [-1, 2 ** 53]],
    ["limit", "tcu.R2", [0, 101]],
  ] as const)("names a wrong %s and the rule %s", async (field, rule, outside) => {
    for (const value of [1.5, "1", null, true, Number.NaN, Number.POSITIVE_INFINITY, ...outside]) {
      const kind = Number.isInteger(value) ? "invalid_argument" : "invalid_input";
      const [offset, limit] = (field === "offset" ? [value, 1] : [0, value]) as [number, number];
      const got = await refusal(() => tcu.listRulings(offset, limit));
      expect(got, `${value}`).toEqual([kind, field, rule, 0]);
    }
  });

  it("refuses a date with text before or after it, or of no real day", async () => {
    const [row] = recording("tcu", "acordaos-recorte").body as object[];
    for (const dataSessao of ["x02/12/2026", "02/12/2026x", "2/12/2026", "30/02/2026"]) {
      answer(JSON.stringify([{ ...row, dataSessao }]));
      await expect(tcu.listRulings(0, 1)).rejects.toMatchObject({ kind: "upstream" });
    }
  });
});
