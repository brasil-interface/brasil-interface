import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { describe, expect, it } from "vitest";
import * as senado from "../src/domains/senado.js";

async function serve(body: string, status = 200): Promise<{ baseUrl: string; close: () => void }> {
  const server = createServer((_request, response) => {
    response.writeHead(status, { "content-type": "application/json" });
    response.end(body);
  });
  await new Promise<void>((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });
  const { port } = server.address() as AddressInfo;
  return {
    baseUrl: `http://127.0.0.1:${port}`,
    close: () => {
      server.close();
      server.closeAllConnections();
    },
  };
}

describe("senado error shapes (senado.R5, senado.R8)", () => {
  it("raises upstream for a non-object JSON reply", async () => {
    const { baseUrl, close } = await serve("[]");
    try {
      await expect(senado.listSenators({ baseUrl })).rejects.toMatchObject({ kind: "upstream" });
    } finally {
      close();
    }
  });

  it("raises upstream for malformed getMatter replies", async () => {
    for (const body of [
      "{}",
      '[{"id":0,"codigoMateria":160000,"identificacao":"PL 1","tramitando":"Sim"}]',
    ]) {
      const { baseUrl, close } = await serve(body);
      try {
        await expect(senado.getMatter(160000, { baseUrl })).rejects.toMatchObject({
          kind: "upstream",
        });
      } finally {
        close();
      }
    }
  });
});
