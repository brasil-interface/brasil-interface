import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { describe, expect, it } from "vitest";
import * as ipeadata from "../src/domains/ipeadata.js";

async function serve(
  body: string,
  status = 200,
): Promise<{ baseUrl: string; seen: string[]; close: () => void }> {
  const seen: string[] = [];
  const server = createServer((request, response) => {
    seen.push(request.url ?? "");
    response.writeHead(status, { "content-type": "application/json" });
    response.end(body);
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

describe("ipeadata encoding and parsing", () => {
  it("encodes single quotes doubled and RFC 3986 punctuation", async () => {
    const { baseUrl, seen, close } = await serve('{"value":[]}');
    try {
      expect(await ipeadata.getMetadata("A'B*C", { baseUrl })).toBeNull();
      expect(await ipeadata.getValues("A'B*C", { baseUrl })).toEqual([]);
      expect(seen).toEqual([
        "/api/odata4/Metadados('A%27%27B%2AC')",
        "/api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC')",
      ]);
    } finally {
      close();
    }
  });

  it("expands scientific notation without float rounding", async () => {
    const payload =
      '{"value":[{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""}]}';
    const { baseUrl, close } = await serve(payload);
    try {
      const rows = await ipeadata.getValues("S", { baseUrl });
      expect(rows.map((r) => r.value)).toEqual(["0.0000000076183", "12300", "0", null]);
    } finally {
      close();
    }
  });

  it("rejects out-of-range exponents and missing keys as upstream", async () => {
    const badExp = await serve(
      '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":1e325,"NIVNOME":"","TERCODIGO":""}]}',
    );
    try {
      await expect(ipeadata.getValues("S", { baseUrl: badExp.baseUrl })).rejects.toMatchObject({
        kind: "upstream",
      });
    } finally {
      badExp.close();
    }
    const missingKey = await serve('{"value":[{"SERCODIGO":"A"}]}');
    try {
      await expect(
        ipeadata.getMetadata("A", { baseUrl: missingKey.baseUrl }),
      ).rejects.toMatchObject({ kind: "upstream" });
    } finally {
      missingKey.close();
    }
  });
});
