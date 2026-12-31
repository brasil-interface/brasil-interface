// A setting of the whole program, made for another purpose, does not turn off the check of the server when a request
// has a secret (govbr.R5). In a file of its own, because the settings are global. Every certificate is made here.
import { createServer, type Server } from "node:https";
import type { AddressInfo } from "node:net";
import { getCACertificates, setDefaultCACertificates } from "node:tls";
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { type Client, clientOf, request } from "../src/http.js";
import { type Issued, issue } from "./certificates.js";

const GLOBAL = globalThis as unknown as Record<symbol, object>;
/** Where `setGlobalDispatcher` of undici keeps the client of every `fetch`. */
const DISPATCHER = Symbol.for("undici.globalDispatcher.1");
const SECRET = { headers: { authorization: "Basic invented" }, secret: true };

const root = issue("Invented CA", "ca");
const servers: Server[] = [];
let requests = 0;
let trusted: string[] = [];

/** A client of a new server that shows this certificate. */
async function clientTo({ certPem: cert, keyPem: key }: Issued): Promise<Client> {
  const server = createServer({ cert, key }, (_, reply) => {
    requests += 1;
    reply.end("{}");
  });
  servers.push(server);
  await new Promise<void>((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });
  return clientOf("f", `https://127.0.0.1:${(server.address() as AddressInfo).port}`);
}

/** What `setGlobalDispatcher(new Agent({ connect: { rejectUnauthorized: false } }))` does. */
function trustAllDispatcher(): () => void {
  const saved = GLOBAL[DISPATCHER] as object;
  const Agent = saved.constructor as new (options: object) => object;
  GLOBAL[DISPATCHER] = new Agent({ connect: { rejectUnauthorized: false } });
  return () => {
    GLOBAL[DISPATCHER] = saved;
  };
}

function trustAllEnvironment(): () => void {
  vi.stubEnv("NODE_TLS_REJECT_UNAUTHORIZED", "0");
  return () => vi.unstubAllEnvs();
}

beforeAll(async () => {
  trusted = getCACertificates("default");
  setDefaultCACertificates([root.certPem]);
  // The first fetch makes the dispatcher.
  await fetch("data:,").then((reply) => reply.text());
  await fetch("http://127.0.0.1:1/").catch(() => undefined);
});

afterAll(() => {
  setDefaultCACertificates(trusted);
});

beforeEach(() => {
  requests = 0;
});

afterEach(() => {
  for (const server of servers.splice(0)) {
    server.closeAllConnections();
    server.close();
  }
});

describe.each([
  ["NODE_TLS_REJECT_UNAUTHORIZED=0", trustAllEnvironment],
  ["setGlobalDispatcher", trustAllDispatcher],
])("a request with a secret, with %s", (_, setting) => {
  let restore: () => void;
  beforeEach(() => {
    restore = setting();
  });
  afterEach(() => restore());

  it.each([
    ["that nobody trusts", issue("127.0.0.1", "server")],
    ["of another host", issue("127.0.0.2", "server", root)],
  ])("refuses a certificate %s", async (_name, certificate) => {
    const client = await clientTo(certificate);
    await expect(request(client, "/token", SECRET)).rejects.toMatchObject({ kind: "network" });
    expect(requests).toBe(0);
    // The same server takes a request of a client that uses the setting.
    expect(await request(client, "/token")).toEqual({ status: 200, text: "{}" });
    expect(requests).toBe(1);
  });
});

it("a request with a secret takes a certificate from an authority that the program added", async () => {
  const client = await clientTo(issue("127.0.0.1", "server", root));
  expect(await request(client, "/token", SECRET)).toEqual({ status: 200, text: "{}" });
  expect(requests).toBe(1);
});
