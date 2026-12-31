import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { describe, expect, it } from "vitest";
import * as tcu from "../src/domains/tcu.js";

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
