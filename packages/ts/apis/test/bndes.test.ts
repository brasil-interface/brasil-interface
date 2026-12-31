import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import * as bndes from "../src/domains/bndes.js";
import { BrasilInterfaceApiError } from "../src/errors.js";

let server: Server;
let baseUrl: string;
let nextStatus = 200;
let nextBody = "{}";
let lastPath = "";

beforeAll(async () => {
  server = createServer((req, res) => {
    lastPath = req.url ?? "";
    res.writeHead(nextStatus, { "content-type": "application/json" });
    res.end(nextBody);
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});

afterAll(() => {
  server.close();
});

function errorOf(p: Promise<unknown>): Promise<BrasilInterfaceApiError> {
  return p.then(
    () => {
      throw new Error("expected rejection");
    },
    (err: unknown) => err as BrasilInterfaceApiError,
  );
}

const VALID_SUMMARY = {
  id: "00000000-0000-4000-8000-000000000001",
  name: "exemplo",
  title: "Exemplo",
  notes: null,
  url: "",
  organization: null,
  metadata_modified: null,
  num_resources: 0,
};

const VALID_DATASET = {
  id: "00000000-0000-4000-8000-000000000001",
  name: "exemplo",
  title: "Exemplo",
  notes: "n",
  url: "https://dadosabertos.bndes.gov.br/dataset/exemplo",
  organization: { title: "BNDES" },
  license_title: "ODbL",
  metadata_modified: "2026-12-01T00:00:00",
  tags: [{ name: "a" }],
  resources: [
    {
      id: "r1",
      name: "CSV",
      format: "CSV",
      url: "",
      description: null,
      size: null,
      last_modified: null,
    },
  ],
};

function omit(obj: Record<string, unknown>, key: string): Record<string, unknown> {
  const copy = { ...obj };
  delete copy[key];
  return copy;
}

const BAD_SEARCH_BODIES = [
  "[]",
  JSON.stringify({ success: false, result: {} }),
  JSON.stringify({ success: true, result: [] }),
  JSON.stringify({ success: true, result: { count: -1, results: [] } }),
  JSON.stringify({ success: true, result: { count: 1, results: "nope" } }),
  JSON.stringify({ success: true, result: { count: 1, results: [{}] } }),
  JSON.stringify({
    success: true,
    result: { count: 1, results: [{ ...VALID_SUMMARY, id: 1 }] },
  }),
  JSON.stringify({
    success: true,
    result: { count: 1, results: [{ ...VALID_SUMMARY, notes: 1 }] },
  }),
  JSON.stringify({
    success: true,
    result: { count: 1, results: [{ ...VALID_SUMMARY, organization: 1 }] },
  }),
  JSON.stringify({
    success: true,
    result: {
      count: 1,
      results: [{ ...VALID_SUMMARY, organization: { title: 1 } }],
    },
  }),
  JSON.stringify({
    success: true,
    result: { count: 1, results: [omit(VALID_SUMMARY, "notes")] },
  }),
  JSON.stringify({
    success: true,
    result: { count: 1, results: [omit(VALID_SUMMARY, "organization")] },
  }),
];

describe("bndes.searchDatasets", () => {
  it("encodes RFC 3986 special chars and computes hasMore", async () => {
    nextStatus = 200;
    nextBody = JSON.stringify({
      success: true,
      result: { count: 25, results: [VALID_SUMMARY] },
    });
    const page = await bndes.searchDatasets({ query: "a!b'c(d)*e~" }, { baseUrl });
    expect(lastPath).toBe("/api/3/action/package_search?q=a%21b%27c%28d%29%2Ae~&rows=20&start=0");
    expect(page.hasMore).toBe(true);
    expect(page.items[0]?.link).toBeNull();
  });

  it.each<[unknown, string, string]>([
    [null, "query", "bndes.R1"],
    [[], "query", "bndes.R1"],
    [{ query: "ok", extra: 1 }, "extra", "C-OPT-1"],
    [{ query: "ok\uD800" }, "query", "bndes.R1"],
    [{ query: "" }, "query", "bndes.R1"],
    [{ query: "x".repeat(257) }, "query", "bndes.R1"],
    [{ query: "ok", page: 0 }, "page", "bndes.R1"],
    [{ query: "ok", page: 1.5 }, "page", "bndes.R1"],
    [{ query: "ok", page: 450_359_962_737_050 }, "page", "bndes.R1"],
  ])("refuses invalid query %j", async (input, field, rule) => {
    const err = await errorOf(
      bndes.searchDatasets(input as bndes.BndesDatasetSearchQuery, { baseUrl }),
    );
    expect(err).toBeInstanceOf(BrasilInterfaceApiError);
    expect([err.kind, err.field, err.rule]).toEqual(["invalid_argument", field, rule]);
  });

  it("maps 404 to not_found", async () => {
    nextStatus = 404;
    nextBody = "{}";
    const err = await errorOf(bndes.searchDatasets({ query: "x" }, { baseUrl }));
    expect(err.kind).toBe("not_found");
  });

  it.each(BAD_SEARCH_BODIES)("maps malformed search reply %s to upstream", async (body) => {
    nextStatus = 200;
    nextBody = body;
    const err = await errorOf(bndes.searchDatasets({ query: "x" }, { baseUrl }));
    expect(err.kind).toBe("upstream");
  });
});

describe("bndes.getDataset", () => {
  it("returns full dataset or null on 404", async () => {
    nextStatus = 200;
    nextBody = JSON.stringify({ success: true, result: VALID_DATASET });
    const ds = await bndes.getDataset("exemplo", { baseUrl });
    expect(ds?.tags).toEqual(["a"]);
    expect(ds?.resources[0]?.resourceLink).toBeNull();

    nextStatus = 200;
    nextBody = JSON.stringify({
      success: true,
      result: {
        ...VALID_DATASET,
        resources: [{ ...VALID_DATASET.resources[0], size: 512 }],
      },
    });
    expect((await bndes.getDataset("exemplo", { baseUrl }))?.resources[0]?.size).toBe(512);

    nextStatus = 404;
    nextBody = "{}";
    expect(await bndes.getDataset("missing", { baseUrl })).toBeNull();
  });

  it("refuses lone surrogates", async () => {
    const err = await errorOf(bndes.getDataset("bad\uD800", { baseUrl }));
    expect([err.kind, err.field, err.rule]).toEqual(["invalid_input", "name", "bndes.R2"]);
  });

  it.each<string>([
    JSON.stringify({
      success: true,
      result: { ...VALID_DATASET, tags: "nope" },
    }),
    JSON.stringify({
      success: true,
      result: { ...VALID_DATASET, resources: "nope" },
    }),
    JSON.stringify({
      success: true,
      result: {
        ...VALID_DATASET,
        resources: [omit(VALID_DATASET.resources[0] as Record<string, unknown>, "size")],
      },
    }),
  ])("maps malformed dataset reply %s to upstream", async (body) => {
    nextStatus = 200;
    nextBody = body;
    const err = await errorOf(bndes.getDataset("exemplo", { baseUrl }));
    expect(err.kind).toBe("upstream");
  });
});
