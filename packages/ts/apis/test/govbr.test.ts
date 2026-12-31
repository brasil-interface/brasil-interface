import { createHash, createHmac, generateKeyPairSync, sign } from "node:crypto";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { inspect } from "node:util";
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import {
  type AuthorizationRequest,
  authorizationUrl,
  type ExchangeRequest,
  exchangeCode,
  STAGING_ISSUER,
} from "../src/domains/govbr.js";
import type { BrasilInterfaceApiError } from "../src/errors.js";

// Every person, client, code and key here is invented, and the keys are new in each run.
const VERIFIER = "invented-verifier-0123456789-0123456789-abcdef";
const CLIENT = "test-client.example";
const ID_CLAIM = "00000000191";
const SECRETS = [
  "invented-secret",
  "invented-code",
  VERIFIER,
  "state-1",
  "nonce-1",
  ID_CLAIM,
  "eyJ",
];

const key = generateKeyPairSync("rsa", { modulusLength: 2048 });
const other = generateKeyPairSync("rsa", { modulusLength: 2048 });
const weak = generateKeyPairSync("rsa", { modulusLength: 1024 });
const jwk = { ...key.publicKey.export({ format: "jwk" }), kid: "rsa1", use: "sig", alg: "RS256" };

function b64(value: unknown): string {
  return Buffer.from(JSON.stringify(value)).toString("base64url");
}

function now(): number {
  return Math.floor(Date.now() / 1000);
}

let server: Server;
let issuer = "";
let requests: { url: string; headers: Record<string, unknown>; body: string }[] = [];
let tokenReply: { status: number; body: string; headers?: Record<string, string> };
let jwkReply: typeof tokenReply;

function claims(change: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    iss: issuer,
    aud: CLIENT,
    sub: ID_CLAIM,
    nonce: "nonce-1",
    exp: now() + 60,
    ...change,
  };
}

function signed(
  payload: Record<string, unknown>,
  header: Record<string, unknown> = {},
  signer = key.privateKey,
): string {
  const input = `${b64({ alg: "RS256", kid: "rsa1", ...header })}.${b64(payload)}`;
  return `${input}.${sign("sha256", Buffer.from(input), signer).toString("base64url")}`;
}

function signedWithSecret(secret: string): string {
  const input = `${b64({ alg: "HS256", kid: "rsa1" })}.${b64(claims())}`;
  return `${input}.${createHmac("sha256", secret).update(input).digest("base64url")}`;
}

function serve(token: unknown): void {
  tokenReply = { status: 200, body: JSON.stringify({ access_token: "invented", id_token: token }) };
}

function exchange(
  change: Partial<ExchangeRequest> = {},
  options = {},
): ReturnType<typeof exchangeCode> {
  return exchangeCode(
    {
      clientId: CLIENT,
      clientSecret: "invented-secret",
      redirectUri: "https://app.example/back",
      code: "invented-code",
      state: "state-1",
      expectedState: "state-1",
      expectedNonce: "nonce-1",
      codeVerifier: VERIFIER,
      issuer,
      ...change,
    },
    options,
  );
}

/** Kind, rule and field of the error, after a check that nothing secret is in it or in its cause (govbr.R8). */
async function failure(run: () => unknown): Promise<unknown[]> {
  try {
    await run();
  } catch (error) {
    const shown = inspect(error, { depth: 9, showHidden: true });
    if (SECRETS.some((secret) => shown.includes(secret))) {
      throw new Error("the error shows a secret");
    }
    const { kind, rule, field } = error as BrasilInterfaceApiError;
    return [kind, rule, field];
  }
  throw new Error("no error was raised");
}

beforeAll(async () => {
  server = createServer((req, res) => {
    let body = "";
    req.on("data", (part) => {
      body += part;
    });
    req.on("end", () => {
      requests.push({ url: `${req.method} ${req.url}`, headers: req.headers, body });
      const reply = req.url === "/jwk" ? jwkReply : tokenReply;
      res.writeHead(reply.status, reply.headers ?? {});
      res.end(reply.body);
    });
  });
  await new Promise<void>((resolve) => {
    server.listen(0, "127.0.0.1", resolve);
  });
  issuer = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
});

afterAll(() => {
  server.close();
});

beforeEach(() => {
  requests = [];
  jwkReply = { status: 200, body: JSON.stringify({ keys: [jwk] }) };
  serve(signed(claims()));
});

describe("authorizationUrl", () => {
  const base: AuthorizationRequest = {
    clientId: CLIENT,
    redirectUri: "https://app.example/back?a=1&b=2",
    state: "state-1",
    nonce: "nonce-1",
    codeVerifier: VERIFIER,
  };

  it("builds the production address, with the challenge and not the verifier", async () => {
    const text = await authorizationUrl(base);
    const url = new URL(text);
    expect(url.origin + url.pathname).toBe("https://sso.acesso.gov.br/authorize");
    expect(Object.fromEntries(url.searchParams)).toEqual({
      response_type: "code",
      client_id: CLIENT,
      scope: "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken",
      redirect_uri: "https://app.example/back?a=1&b=2",
      nonce: "nonce-1",
      state: "state-1",
      code_challenge: createHash("sha256").update(VERIFIER).digest("base64url"),
      code_challenge_method: "S256",
    });
    expect(text).not.toContain(VERIFIER);
  });

  it("computes the challenge of RFC 7636, appendix B", async () => {
    const codeVerifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
    expect(await authorizationUrl({ ...base, codeVerifier })).toContain(
      "code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&",
    );
  });

  it.each([STAGING_ISSUER, STAGING_ISSUER.slice(0, -1), "http://127.0.0.1:8080"])(
    "takes the issuer %s",
    async (given) => {
      const root = given.endsWith("/") ? given : `${given}/`;
      const url = await authorizationUrl({ ...base, issuer: given });
      expect(url.startsWith(`${root}authorize?`)).toBe(true);
    },
  );

  it.each([
    "",
    "http://sso.acesso.gov.br/",
    "https://sso.acesso.gov.br//",
    "https://sso.acesso.gov.br.evil.example/",
    "https://user@sso.acesso.gov.br/",
    "http://localhost:8080/",
    "http://127.0.0.1/",
    "http://127.0.0.1:0/",
    "http://127.0.0.1:65536/",
    "http://127.0.0.1:8080@evil.example/",
    "http://127.0.0.1:8080/x/",
    "https://127.0.0.1:8080/",
  ])("refuses the issuer %j", async (given) => {
    expect(await failure(() => authorizationUrl({ ...base, issuer: given }))).toEqual([
      "invalid_argument",
      "govbr.R1",
      "issuer",
    ]);
  });

  it.each([
    [{ clientId: " " }, "govbr.R2", "clientId"],
    [{ redirectUri: "" }, "govbr.R2", "redirectUri"],
    [{ state: "" }, "govbr.R2", "state"],
    [{ nonce: undefined }, "govbr.R2", "nonce"],
    [{ scope: "email openid2" }, "govbr.R2", "scope"],
    [{ codeVerifier: undefined }, "govbr.R3", "codeVerifier"],
    [{ codeVerifier: "a".repeat(42) }, "govbr.R3", "codeVerifier"],
    [{ codeVerifier: "a".repeat(129) }, "govbr.R3", "codeVerifier"],
    [{ codeVerifier: `${"a".repeat(43)}+` }, "govbr.R3", "codeVerifier"],
  ])("refuses %j", async (change, rule, field) => {
    const request = { ...base, ...change } as AuthorizationRequest;
    expect(await failure(() => authorizationUrl(request))).toEqual([
      "invalid_argument",
      rule,
      field,
    ]);
  });
});

describe("exchangeCode", () => {
  it("sends the code once and returns who logged in", async () => {
    const exp = now() + 60;
    serve(
      signed(
        claims({
          exp,
          nbf: now() - 1,
          azp: CLIENT,
          aud: ["another", CLIENT],
          name: "Pessoa Inventada",
          email: "pessoa@example.com",
          email_verified: "true",
          amr: ["passwd", "captcha"],
          reliability_info: { level: "gold" },
        }),
      ),
    );
    expect(await exchange({ issuer: issuer.slice(0, -1) })).toEqual({
      sub: ID_CLAIM,
      issuer,
      expiresAt: exp,
      name: "Pessoa Inventada",
      email: "pessoa@example.com",
      emailVerified: true,
      amr: ["passwd", "captcha"],
      level: "gold",
    });
    expect(requests.map(({ url }) => url)).toEqual(["POST /token", "GET /jwk"]);
    expect(requests[0]?.headers["authorization"]).toBe(
      `Basic ${Buffer.from(`${CLIENT}:invented-secret`).toString("base64")}`,
    );
    expect(requests[1]?.headers["authorization"]).toBeUndefined();
    expect(Object.fromEntries(new URLSearchParams(requests[0]?.body))).toEqual({
      grant_type: "authorization_code",
      code: "invented-code",
      redirect_uri: "https://app.example/back",
      code_verifier: VERIFIER,
    });
  });

  it.each([
    [{}, null, null],
    [{ email_verified: false }, false, null],
    [{ email_verified: true }, true, null],
    [{ email_verified: 1, name: 1, amr: [1], reliability_info: null }, null, null],
    [{ amr: "passwd", reliability_info: { level: "silver" } }, null, "silver"],
  ])("reads the optional claims of %j", async (change, emailVerified, level) => {
    serve(signed(claims(change)));
    expect(await exchange()).toMatchObject({ emailVerified, level, name: null, amr: null });
  });

  it("refuses a state of another session before any request", async () => {
    const got = await failure(() => exchange({ state: "state-2" }));
    expect(got).toEqual(["invalid_input", "govbr.R4", "state"]);
    expect(requests).toEqual([]);
  });

  it.each([
    "clientId",
    "clientSecret",
    "redirectUri",
    "code",
    "state",
    "expectedState",
    "expectedNonce",
  ])("needs %s", async (field) => {
    const got = await failure(() => exchange({ [field]: "" }));
    expect(got).toEqual(["invalid_argument", "govbr.R4", field]);
    expect(requests).toEqual([]);
  });

  const embedded = { ...other.publicKey.export({ format: "jwk" }), kid: "rsa1" };
  const bad: [string, () => unknown][] = [
    ["wrong nonce", () => signed(claims({ nonce: "nonce-2" }))],
    ["no nonce", () => signed(claims({ nonce: undefined }))],
    ["wrong audience", () => signed(claims({ aud: "another" }))],
    ["audience list without the client", () => signed(claims({ aud: ["another"] }))],
    ["wrong azp", () => signed(claims({ azp: "another" }))],
    ["wrong issuer", () => signed(claims({ iss: "https://evil.example/" }))],
    ["issuer without its slash", () => signed(claims({ iss: issuer.slice(0, -1) }))],
    ["expired", () => signed(claims({ exp: now() - 1 }))],
    ["no exp", () => signed(claims({ exp: undefined }))],
    ["not valid yet", () => signed(claims({ nbf: now() + 60 }))],
    ["no sub", () => signed(claims({ sub: undefined }))],
    ["blank sub", () => signed(claims({ sub: " " }))],
    ["alg none", () => `${b64({ alg: "none", kid: "rsa1" })}.${b64(claims())}.`],
    [
      "HS256 with the public key as the secret",
      () => signedWithSecret(key.publicKey.export({ format: "pem", type: "spki" }) as string),
    ],
    ["RS512", () => signed(claims(), { alg: "RS512" })],
    ["unknown kid", () => signed(claims(), { kid: "rsa2" })],
    ["no kid", () => signed(claims(), { kid: undefined })],
    ["another key", () => signed(claims(), {}, other.privateKey)],
    ["a key inside the token", () => signed(claims(), { jwk: embedded }, other.privateKey)],
    [
      "changed claims",
      () => {
        const [head, , signature] = signed(claims()).split(".");
        return `${head}.${b64(claims({ sub: "00000000272" }))}.${signature}`;
      },
    ],
    ["not a token", () => "x"],
  ];
  it.each(bad)("refuses a token with %s", async (_name, token) => {
    serve(token());
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R6", null]);
  });

  it("refuses an RSA key under 2048 bits, and a key list of the wrong shape", async () => {
    const small = { ...weak.publicKey.export({ format: "jwk" }), kid: "rsa1" };
    serve(signed(claims(), {}, weak.privateKey));
    jwkReply = { status: 200, body: JSON.stringify({ keys: [small] }) };
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R6", null]);
    jwkReply = { status: 200, body: "{}" };
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R6", null]);
  });

  it.each([
    [400, "invalid_input", "govbr.R5", "code"],
    [401, "auth", "govbr.R5", null],
    [403, "auth", "govbr.R5", null],
    [404, "upstream", "govbr.R5", null],
    [429, "rate_limited", "C-ERR-2", null],
    [503, "upstream", "govbr.R5", null],
  ])("maps HTTP %i of the token address, with no retry", async (status, ...expected) => {
    tokenReply = { status, body: "" };
    expect(await failure(() => exchange())).toEqual(expected);
    expect(requests).toHaveLength(1);
  });

  it("follows no redirect", async () => {
    tokenReply = { status: 307, body: "", headers: { location: `${issuer}elsewhere` } };
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R5", null]);
    expect(requests).toHaveLength(1);
  });

  it.each(["", "null", "[]", "{}", '{"id_token":1}'])(
    "refuses the token reply %j",
    async (body) => {
      tokenReply = { status: 200, body };
      expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R5", null]);
    },
  );

  it("refuses a reply over 1 MiB", async () => {
    tokenReply = { status: 200, body: " ".repeat(1024 * 1024 + 1) };
    expect(await failure(() => exchange())).toEqual(["upstream", "C-ERR-2", null]);
  });

  it("raises upstream when the key address fails", async () => {
    jwkReply = { status: 500, body: "" };
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R5", null]);
  });

  it("raises network when nothing listens, and checks the options", async () => {
    expect(await failure(() => exchange({ issuer: "http://127.0.0.1:1/" }))).toEqual([
      "network",
      "C-ERR-2",
      null,
    ]);
    expect(await failure(() => exchange({}, { timeout: 0 }))).toEqual([
      "invalid_argument",
      "C-NET-2",
      "timeout",
    ]);
  });
});
