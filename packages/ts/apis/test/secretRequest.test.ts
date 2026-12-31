// A request with a secret does not use fetch, and must read a reply just as fetch does.
import { createServer } from "node:http";
import { type AddressInfo, createServer as createTcpServer, type Server } from "node:net";
import { brotliCompressSync, deflateRawSync, deflateSync, gzipSync } from "node:zlib";
import { afterEach, describe, expect, it } from "vitest";
import { exchangeCode } from "../src/domains/govbr.js";
import { type Client, clientOf, request } from "../src/http.js";

const TEXT = "invented ".repeat(1000);
const servers: Server[] = [];

async function clientTo(server: Server, timeout = 5000): Promise<Client> {
  servers.push(server);
  await new Promise<void>((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });
  return clientOf("f", `http://127.0.0.1:${(server.address() as AddressInfo).port}`, { timeout });
}

/** A client of a server that sends these bytes, then ends the connection or leaves it open. */
function rawClient(raw: string, end = true, timeout = 5000): Promise<Client> {
  const server = createTcpServer((socket) => {
    socket.on("error", () => undefined);
    socket.once("data", () => (end ? socket.end(raw) : socket.write(raw)));
  });
  return clientTo(server, timeout);
}

/** The text, or the kind of the error, with fetch and with a secret. */
function both(client: Client, maxBody = 1024 * 1024): Promise<unknown[]> {
  return Promise.all(
    [false, true].map((secret) =>
      request(client, "/x", { secret, maxBody }).then(
        ({ text }) => text,
        ({ kind }: { kind: string }) => ({ kind }),
      ),
    ),
  );
}

afterEach(() => {
  for (const server of servers.splice(0)) {
    server.close();
  }
});

const zipped = gzipSync(TEXT);
describe("the body of a reply to a request with a secret", () => {
  it.each([
    ["gzip", zipped, TEXT],
    ["X-GZIP", zipped, TEXT],
    ["deflate", deflateSync(TEXT), TEXT],
    ["deflate", deflateRawSync(TEXT), TEXT],
    ["br", brotliCompressSync(TEXT), TEXT],
    ["gzip, br", brotliCompressSync(zipped), TEXT],
    ["identity", Buffer.from(TEXT), TEXT],
    ["gzip", Buffer.alloc(0), ""],
    // The checksum at the end is not there.
    ["gzip", zipped.subarray(0, -8), TEXT],
    ["gzip", Buffer.from("not gzip"), { kind: "network" }],
    ["other, gzip", zipped, { kind: "upstream" }],
    ["gzip, gzip, gzip, gzip, gzip", gzipSync(gzipSync(gzipSync(gzipSync(zipped)))), TEXT],
    ["x, x, x, x, x, x", Buffer.from(TEXT), { kind: "network" }],
  ])("is decoded as fetch does: %s", async (coding, body, expected) => {
    const server = createServer((_, reply) => {
      reply.writeHead(200, { "content-encoding": coding }).end(body);
    });
    expect(await both(await clientTo(server))).toEqual([expected, expected]);
  });

  it("has the limit after it is decoded", async () => {
    const server = createServer((_, reply) => {
      reply.writeHead(200, { "content-encoding": "gzip" }).end(gzipSync(" ".repeat(2 ** 20 + 1)));
    });
    const over = { kind: "upstream" };
    expect(await both(await clientTo(server))).toEqual([over, over]);
  });
});

describe("a request with a secret", () => {
  it.each([
    ["is cut short", "HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\n{}"],
    ["changes the protocol", "HTTP/1.1 101 X\r\nUpgrade: x\r\nConnection: upgrade\r\n\r\n"],
    ["is empty", ""],
  ])("raises network when the reply %s", async (_, raw) => {
    const broken = { kind: "network" };
    expect(await both(await rawClient(raw))).toEqual([broken, broken]);
  });

  it.each([
    ["the head", ""],
    ["the body", "HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\n{}"],
    ["the end of a body with no length", "HTTP/1.1 200 OK\r\n\r\n{}"],
  ])("raises timeout when %s does not come, and closes the connection", async (_, raw) => {
    let closed = 0;
    const server = createTcpServer((socket) => {
      socket
        .on("error", () => undefined)
        .on("close", () => {
          closed += 1;
        });
      socket.once("data", () => socket.write(raw));
    });
    const client = await clientTo(server, 200);
    await expect(request(client, "/x", { secret: true })).rejects.toMatchObject({
      kind: "timeout",
    });
    await expect.poll(() => closed).toBe(1);
  });

  it.each([
    ["one", "Retry-After: 7\r\n", 7],
    ["none", "", null],
    // Two give no wait (DEC-343).
    ["two", "Retry-After: 7\r\nRetry-After: 7\r\n", null],
  ])("reads the Retry-After: %s", async (_, header, retryAfter) => {
    const client = await rawClient(`HTTP/1.1 429 X\r\n${header}Content-Length: 0\r\n\r\n`);
    await expect(request(client, "/x", { secret: true })).rejects.toMatchObject({
      kind: "rate_limited",
      retryAfter,
    });
  });

  it("goes with no TLS to 127.0.0.1 alone", async () => {
    const client = await rawClient("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n{}");
    const other = { ...client, baseUrl: client.baseUrl.replace("127.0.0.1", "127.0.0.2") };
    await expect(request(other, "/x", { secret: true })).rejects.toMatchObject({ kind: "network" });
    expect(await request(client, "/x", { secret: true })).toEqual({ status: 200, text: "{}" });
  });

  it("gives a documented error for a client secret that no server takes", async () => {
    const { baseUrl: issuer } = await rawClient("HTTP/1.1 431 X\r\nContent-Length: 0\r\n\r\n");
    const result = exchangeCode({
      clientId: "test-client.example",
      clientSecret: "é".repeat(200_000),
      redirectUri: "https://app.example/back",
      code: "invented-code",
      state: "s",
      expectedState: "s",
      expectedNonce: "n",
      codeVerifier: "invented-verifier-0123456789-0123456789-abcdef",
      issuer,
    });
    // The server closes before it has read all, so its answer may be lost.
    await expect(result).rejects.toMatchObject({ kind: expect.stringMatching("network|upstream") });
  });
});
