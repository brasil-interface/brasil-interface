import { createHash } from "node:crypto";
import { describe, expect, it } from "vitest";
import {
  type AuthorizationRequest,
  authorizationUrl,
  STAGING_ISSUER,
} from "../src/domains/govbr.js";
import type { BrasilInterfaceApiError } from "../src/errors.js";

// Every client and code here is invented.
const VERIFIER = "invented-verifier-0123456789-0123456789-abcdef";
const CLIENT = "test-client.example";

/** Kind, rule and field of the error, whose text does not have the verifier (govbr.R8). */
async function failure(run: () => Promise<string>): Promise<unknown[]> {
  const error = (await run().catch((e: unknown) => e)) as BrasilInterfaceApiError;
  if (String(error).includes(VERIFIER)) {
    throw new Error("the error shows a secret");
  }
  return [error.kind, error.rule, error.field];
}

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
