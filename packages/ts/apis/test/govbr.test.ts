import { constants, createHash, createHmac, generateKeyPairSync, sign, verify } from "node:crypto";
import { Agent, createServer, type Server } from "node:http";
import { type AddressInfo, connect, createServer as createTcpServer } from "node:net";
import { inspect } from "node:util";
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import {
  type AuthorizationRequest,
  authorizationUrl,
  type ExchangeRequest,
  exchangeCode,
  STAGING_ISSUER,
} from "../src/domains/govbr.js";
import type { BrasilInterfaceApiError } from "../src/errors.js";
import type { ClientOptions } from "../src/http.js";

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
const jwk = { ...key.publicKey.export({ format: "jwk" }), kid: "rsa1", use: "sig", alg: "RS256" };

// An invented RSA key of 2,047 bits, public part only, and its signature of a token that is good but for the key.
const WEAK_MODULUS = [
  "W4lr1GTCRD6_HhIH57neSHq3yKhsN_ZeVQHjBQh6i-iE4CsUU9710dhdY1Bw4RdH_UA7NCohxstqvPukUiHJDjo6nA",
  "vOJfU6OoWh2_B2FttddBXp7ImiGxd0mszcFrmX-yOj31EvAjzLkKlxzXvohzywsrN8seu_HtCrWjw3AQWPZcZ_XZS-",
  "doNyakVATAnQZgGkzSB7gclSCS0lfR4mRExX9i-BX9nqHJG3zcJdCo-7KDSEZQKdm_tJVov5EEybRhW2YCmOZ-PbeK",
  "qOfTiY6OhNPMIFV3ISG44XyVRKwVOThvxglMyP3wl67NXoqaLoUDkfXapZ1-AkILLOFTmOIQ",
].join("");
const WEAK_SIGNATURE = [
  "SUSQ03FcZWA8PmfFJPfVdM_DZ4v4hRzMXypjs1BInTsn8RWRu0b9OEWBfTrpL0v4zSjizWgxe2IBRefkIjC3RnYG-h",
  "GSYjBkAwGOY5dhMjYEoYfoxMl9qdOSKegHIIxqrHACDNMGLwd43gkkuDw34qd5k7dKSX6NnbwowuqUVZ3P2XEt0IeH",
  "K07ULxt9LSf-EOF9GdEcLsRVzo2Ma-foOeCIxC3Cm5R7OseHxYuXuzpCGcNOmo51yLfl6pgTHfACkadiTz--IYzyau",
  "Z1Yov9J3D2RllyYF59obWYdaxOGSr8ARzpfYHAip82oEsw-lX-_0mIwcRRUUG0zPsDXmJZJQ",
].join("");
const WEAK_CLAIMS =
  '{"iss":"http://127.0.0.1:9/","aud":"test-client.example","sub":"00000000191","nonce":"nonce-1","exp":4102444800}';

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

afterEach(() => {
  vi.restoreAllMocks();
});

beforeEach(() => {
  // A program can change what fetch does, so no request of the login uses it (govbr.R5).
  vi.stubGlobal("fetch", () => Promise.reject(new Error("fetch")));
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
    [{ clientId: "\u0085\u3000" }, "govbr.R2", "clientId"],
    [{ isuer: "http://127.0.0.1:1/" }, "C-OPT-1", "isuer"],
    [{ isuer: undefined }, "C-OPT-1", "isuer"],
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

it("takes a null optional field as absent, and only an object as a request", async () => {
  const base = { clientId: CLIENT, redirectUri: "r", state: "s", nonce: "\uFEFF" };
  const request = { ...base, codeVerifier: VERIFIER, scope: null, issuer: null };
  const url = await authorizationUrl(request as unknown as AuthorizationRequest);
  expect(url.startsWith("https://sso.acesso.gov.br/authorize?")).toBe(true);
  for (const given of [null, undefined, "text"] as unknown as AuthorizationRequest[]) {
    expect(await failure(() => authorizationUrl(given))).toEqual([
      "invalid_argument",
      "C-OPT-2",
      "request",
    ]);
  }
});

describe("exchangeCode", () => {
  it("refuses a field it does not have, and sends nothing", async () => {
    const extra = { expectednonce: "nonce-1" } as Partial<ExchangeRequest>;
    expect(await failure(() => exchange(extra))).toEqual([
      "invalid_argument",
      "C-OPT-1",
      "expectednonce",
    ]);
    expect(requests).toHaveLength(0);
  });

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
    [{ email_verified: ["true"] }, null, null],
    [{ email_verified: null }, null, null],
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
    ["an unknown crit", () => signed(claims(), { crit: ["exp"] })],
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

  // The key names no algorithm, so only the list of the call refuses these.
  it.each(["RS384", "PS256"])("refuses %s with a key that names no algorithm", async (alg) => {
    jwkReply.body = JSON.stringify({ keys: [{ ...jwk, alg: undefined }] });
    expect(await exchange()).toMatchObject({ sub: ID_CLAIM });
    const input = `${b64({ alg, kid: "rsa1" })}.${b64(claims())}`;
    const [hash, padding] =
      alg === "PS256"
        ? ["sha256", constants.RSA_PKCS1_PSS_PADDING]
        : ["sha384", constants.RSA_PKCS1_PADDING];
    const signer = { key: key.privateKey, padding, saltLength: 32 };
    serve(`${input}.${sign(hash, Buffer.from(input), signer).toString("base64url")}`);
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R6", null]);
  });

  it.each([
    ["a key to encrypt", [{ ...jwk, use: "enc" }]],
    ["a key for RS384", [{ ...jwk, alg: "RS384" }]],
    ["a key for RSA-OAEP", [{ ...jwk, alg: "RSA-OAEP" }]],
    ["two keys of one name", [jwk, jwk]],
  ])("refuses %s", async (_name, keys) => {
    jwkReply.body = JSON.stringify({ keys });
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R6", null]);
  });

  it("refuses a key of 2,047 bits, whose signature is good", async () => {
    const weak = { kty: "RSA", kid: "rsa1", e: "AQAB", n: WEAK_MODULUS };
    const input = `${b64({ alg: "RS256", kid: "rsa1" })}.${Buffer.from(WEAK_CLAIMS).toString("base64url")}`;
    const signature = Buffer.from(WEAK_SIGNATURE, "base64url");
    expect(verify("sha256", Buffer.from(input), { key: weak, format: "jwk" }, signature)).toBe(
      true,
    );
    // The token names port 9, so each connection to it comes here.
    const { port } = server.address() as AddressInfo;
    vi.spyOn(Agent.prototype, "createConnection").mockImplementation(() => connect(port));
    jwkReply = { status: 200, body: JSON.stringify({ keys: [weak] }) };
    serve(`${input}.${WEAK_SIGNATURE}`);
    expect(await failure(() => exchange({ issuer: "http://127.0.0.1:9/" }))).toEqual([
      "upstream",
      "govbr.R6",
      null,
    ]);
  });

  it("refuses a base address, which would get the client secret", async () => {
    const shared: ClientOptions = { timeout: 3000, baseUrl: issuer };
    const answers = [undefined, issuer];
    const changing = Object.defineProperty({}, "baseUrl", { get: () => answers.shift() });
    for (const options of [shared, changing]) {
      expect(await failure(() => exchange({ issuer: STAGING_ISSUER }, options))).toEqual([
        "invalid_argument",
        "govbr.R1",
        "baseUrl",
      ]);
    }
    expect(requests).toEqual([]);
  });

  // Node.js keeps the raw reply in its own error.
  it.each([
    "eyJ invented-code\r\n\r\n",
    "HTTP/1.1 200 OK\r\neyJ invented-code\r\n\r\n",
    'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n{"id_token":"eyJ"}\r\n',
  ])("hides the malformed reply %j", async (raw) => {
    const broken = createTcpServer((socket) => {
      socket.once("data", () => socket.end(raw));
    });
    await new Promise<void>((resolve) => {
      broken.listen(0, "127.0.0.1", resolve);
    });
    const { port } = broken.address() as AddressInfo;
    try {
      expect(await failure(() => exchange({ issuer: `http://127.0.0.1:${port}/` }))).toEqual([
        "network",
        "C-ERR-2",
        null,
      ]);
    } finally {
      broken.close();
    }
  });

  it("refuses a key list of the wrong shape", async () => {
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

  it.each([
    "",
    "null",
    "[]",
    "{}",
    '{"id_token":1}',
    '{"id_token":"x","y":"\\ud800"}', // DEC-801
    `{"id_token":"x","y":${"[".repeat(100)}${"]".repeat(100)}}`, // DEC-800
  ])("refuses the token reply %j", async (body) => {
    tokenReply = { status: 200, body };
    expect(await failure(() => exchange())).toEqual(["upstream", "govbr.R5", null]);
  });

  it("refuses a reply over 1 MiB", async () => {
    const good = jwkReply.body;
    jwkReply.body = good.padEnd(1024 * 1024);
    expect(await exchange()).toMatchObject({ sub: ID_CLAIM });
    jwkReply.body = good.padEnd(1024 * 1024 + 1);
    expect(await failure(() => exchange())).toEqual(["upstream", "C-ERR-2", null]);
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
