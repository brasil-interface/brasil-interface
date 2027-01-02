import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { afterEach, describe, expect, it, vi } from "vitest";
import * as ipeadata from "../src/domains/ipeadata.js";
import { answer, outcome } from "./calls.js";

const FULL_META =
  '{"SERCODIGO":"S","SERNOME":"Name","SERCOMENTARIO":null,' +
  '"SERATUALIZACAO":"2026-01-01T00:00:00Z","BASNOME":"Macro","FNTSIGLA":"IBGE",' +
  '"FNTNOME":"IBGE","FNTURL":"www.ibge.gov.br","PERNOME":"Mensal","UNINOME":"-",' +
  '"MULNOME":null,"SERSTATUS":"A","TEMCODIGO":9,"PAICODIGO":"BRA","SERNUMERICA":false}';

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

async function fetchError(kind: "meta" | "vals", body: string): Promise<unknown> {
  const srv = await serve(body);
  try {
    if (kind === "meta") {
      await ipeadata.getMetadata("S", { baseUrl: srv.baseUrl });
    } else {
      await ipeadata.getValues("S", { baseUrl: srv.baseUrl });
    }
    return undefined;
  } catch (error) {
    return error;
  } finally {
    srv.close();
  }
}

function rowOf(value: string): string {
  return `{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":${value},"NIVNOME":"","TERCODIGO":""}`;
}

describe("ipeadata encoding and values", () => {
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

  it("expands scientific notation, integers, zeros, negatives, and nulls", async () => {
    const payload =
      '{"value":[' +
      '{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-04-01","VALVALOR":64360,"NIVNOME":"E","TERCODIGO":"1"},' +
      '{"SERCODIGO":"S","VALDATA":"1980-05-01","VALVALOR":12.50,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-06-01","VALVALOR":12.0,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-07-01","VALVALOR":0,"NIVNOME":"","TERCODIGO":""},' +
      '{"SERCODIGO":"S","VALDATA":"1980-08-01","VALVALOR":0.5,"NIVNOME":"","TERCODIGO":""}' +
      "]}";
    const { baseUrl, close } = await serve(payload);
    try {
      const rows = await ipeadata.getValues("S", { baseUrl });
      expect(rows.map((r) => r.value)).toEqual([
        "0.0000000076183",
        "12300",
        "0",
        null,
        "64360",
        "12.5",
        "12",
        "0",
        "0.5",
      ]);
    } finally {
      close();
    }
  });
});

describe("ipeadata metadata and errors", () => {
  it("handles lone surrogate, 404, and false/null numeric metadata", async () => {
    await expect(ipeadata.getMetadata("\uD800")).rejects.toMatchObject({
      kind: "invalid_input",
      rule: "ipeadata.R1",
    });
    const notFound = await serve("{}", 404);
    try {
      await expect(ipeadata.getMetadata("S", { baseUrl: notFound.baseUrl })).rejects.toMatchObject({
        kind: "not_found",
      });
    } finally {
      notFound.close();
    }
    const meta = await serve(`{"value":[${FULL_META}]}`);
    try {
      expect((await ipeadata.getMetadata("S", { baseUrl: meta.baseUrl }))?.numeric).toBe(false);
    } finally {
      meta.close();
    }
    const metaNull = await serve(`{"value":[${FULL_META.replace("false", "null")}]}`);
    try {
      expect((await ipeadata.getMetadata("S", { baseUrl: metaNull.baseUrl }))?.numeric).toBeNull();
    } finally {
      metaNull.close();
    }
  });

  it("rejects malformed envelopes, metadata fields, dates, and numeric tokens", async () => {
    const cases: readonly (readonly ["meta" | "vals", string])[] = [
      ["meta", "{}"],
      ["meta", '{"value":[{"SERCODIGO":"A"}]}'],
      ["meta", `{"value":[${FULL_META.replace("false", '"yes"')}]}`],
      ["meta", `{"value":[${FULL_META.replace('"TEMCODIGO":9', '"TEMCODIGO":1.5')}]}`],
      ["meta", `{"value":[${FULL_META.replace('"TEMCODIGO":9', '"TEMCODIGO":2147483648')}]}`],
      [
        "vals",
        '{"value":[{"SERCODIGO":"S","VALDATA":123,"VALVALOR":1,"NIVNOME":"","TERCODIGO":""}]}',
      ],
      [
        "vals",
        '{"value":[{"SERCODIGO":"S","VALDATA":"bad","VALVALOR":1,"NIVNOME":"","TERCODIGO":""}]}',
      ],
      [
        "vals",
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":"1","NIVNOME":"","TERCODIGO":""}]}',
      ],
      [
        "vals",
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":{},"NIVNOME":"","TERCODIGO":""}]}',
      ],
      [
        "vals",
        '{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":1e325,"NIVNOME":"","TERCODIGO":""}]}',
      ],
    ];
    const errors = await Promise.all(cases.map(([kind, body]) => fetchError(kind, body)));
    for (const error of errors) {
      expect(error).toMatchObject({ kind: "upstream" });
    }
  });

  it("reads many values with a long run of zeros inside", async () => {
    const value = `0.1${"0".repeat(9996)}1`; // 10 000 characters, the most a number may have (DEC-800)
    const server = await serve(`{"value":[${Array(400).fill(rowOf(value)).join()}]}`);
    const start = performance.now();
    const found = await ipeadata.getValues("S", { baseUrl: server.baseUrl });
    server.close();
    expect(found.every((row) => row.value === value)).toBe(true);
    expect(found).toHaveLength(400);
    expect(performance.now() - start).toBeLessThan(2000);
  });

  it("refuses a value of 10 001 characters (DEC-800)", async () => {
    const server = await serve(`{"value":[${rowOf(`0.1${"0".repeat(9997)}1`)}]}`);
    const error = await ipeadata.getValues("S", { baseUrl: server.baseUrl }).catch((e) => e);
    server.close();
    expect(error).toMatchObject({ kind: "upstream" });
  });
});

describe("ipeadata values written out in plain digits (ipeadata.R4)", () => {
  afterEach(() => vi.restoreAllMocks());

  it.each([
    ["0.001e2", "0.1"],
    ["0.005e3", "5"],
    ["12.500", "12.5"],
    ["-1.2300e1", "-12.3"],
    ["0.000", "0"],
    ["1e324", `1${"0".repeat(324)}`],
    ["1e-324", `0.${"0".repeat(323)}1`],
  ])("writes %s with no zero to spare", async (json, value) => {
    answer(`{"value":[${rowOf(json)}]}`);
    expect(await ipeadata.getValues("S")).toMatchObject([{ value }]);
  });

  it.each(["1e325", "1e-325", '"1"', "true", "[]", "{}"])(
    "refuses the value %s as upstream",
    async (json) => {
      answer(`{"value":[${rowOf(json)}]}`);
      expect(await outcome(() => ipeadata.getValues("S"))).toMatchObject({ kind: "upstream" });
    },
  );

  it.each(['"x2024-01-01"', '"2024-01-01x"', '"2024-02-30"', '["2024-01-01"]', "20240101"])(
    "refuses the date %s as upstream",
    async (json) => {
      answer(`{"value":[${rowOf("1").replace('"2024-01-01"', json)}]}`);
      expect(await outcome(() => ipeadata.getValues("S"))).toMatchObject({ kind: "upstream" });
    },
  );
});
