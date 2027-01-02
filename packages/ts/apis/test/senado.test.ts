import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it, vi } from "vitest";
import * as senado from "../src/domains/senado.js";
import { answer, recording, refusal } from "./calls.js";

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

describe("senado codes (senado.R1, R7)", () => {
  afterEach(() => vi.restoreAllMocks());

  it("refuses a code that is not an integer from 1 to 2^53 - 1, before any request", async () => {
    for (const code of [0, -1, 1.5, "1", null, true, Number.NaN, 2 ** 53]) {
      for (const run of [senado.getSenator, senado.getMatter]) {
        const got = await refusal(() => run(code as never));
        expect(got, `${code}`).toEqual(["invalid_argument", "code", "senado.R1", 0]);
      }
    }
  });

  it("reads a matter whose id and code are 1, and refuses 0", async () => {
    const [row] = recording("senado", "materia-160000").body as object[];
    answer(JSON.stringify([{ ...row, id: 1, codigoMateria: 1 }]));
    expect(await senado.getMatter(1)).toMatchObject({ id: 1, code: 1 });
    for (const wrong of [{ id: 0 }, { codigoMateria: 0 }]) {
      answer(JSON.stringify([{ ...row, ...wrong }]));
      await expect(senado.getMatter(1)).rejects.toMatchObject({ kind: "upstream" });
    }
  });
});
