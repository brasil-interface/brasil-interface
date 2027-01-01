/**
 * gov.br Login Único, for public bodies only: a production credential needs an official government domain.
 * Rules and sources: `spec/domains/govbr/rules.en.md`.
 */

import {
  base64url,
  createLocalJWKSet,
  decodeProtectedHeader,
  type JSONWebKeySet,
  jwtVerify,
} from "jose";
import { BrasilInterfaceApiError, badArgument, badInput } from "../errors.js";
import { type Client, type ClientOptions, clientOf, jsonOf, MEBIBYTE, request } from "../http.js";
import { trimmed } from "../text.js";

export const PRODUCTION_ISSUER = "https://sso.acesso.gov.br/";
export const STAGING_ISSUER = "https://sso.staging.acesso.gov.br/";
export const DEFAULT_SCOPE =
  "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken";

export interface AuthorizationRequest {
  clientId: string;
  redirectUri: string;
  /** New and random for each login. Keep it in the user's session. */
  state: string;
  /** New and random for each login. Keep it in the user's session. */
  nonce: string;
  /** New and random for each login, 43 to 128 characters (govbr.R3). Keep it in the user's session. */
  codeVerifier: string;
  /** Default DEFAULT_SCOPE. Must include `openid`. */
  scope?: string;
  /** PRODUCTION_ISSUER (the default), STAGING_ISSUER, or `http://127.0.0.1:<port>/` for the fake server. */
  issuer?: string;
}

export interface ExchangeRequest {
  clientId: string;
  clientSecret: string;
  redirectUri: string;
  /** The `code` that came back to `redirectUri`. */
  code: string;
  /** The `state` that came back to `redirectUri`. */
  state: string;
  /** The `state` kept in the user's session. */
  expectedState: string;
  /** The `nonce` kept in the user's session. */
  expectedNonce: string;
  /** The `codeVerifier` kept in the user's session. */
  codeVerifier: string;
  /** As in AuthorizationRequest. */
  issuer?: string;
}

/** Who logged in. An optional value that gov.br did not send is null. */
export interface GovbrSession {
  /** The CPF, as gov.br sent it. */
  sub: string;
  issuer: string;
  /** Seconds since 1970 when the ID token ends. */
  expiresAt: number;
  name: string | null;
  email: string | null;
  emailVerified: boolean | null;
  amr: string[] | null;
  /** The account level, e.g. `gold`. */
  level: string | null;
}

const AUTHORIZATION_FIELDS = [
  "clientId",
  "redirectUri",
  "state",
  "nonce",
  "codeVerifier",
  "scope",
  "issuer",
] as const;
const EXCHANGE_FIELDS = [
  "clientId",
  "clientSecret",
  "redirectUri",
  "code",
  "state",
  "expectedState",
  "expectedNonce",
  "codeVerifier",
  "issuer",
] as const;
const LOCAL_ISSUER = /^http:\/\/127\.0\.0\.1:(?<port>[1-9][0-9]{0,4})\/$/u;
const VERIFIER = /^[A-Za-z0-9\-._~]{43,128}$/u;

function rejected(fn: string, rule: string, what: string): BrasilInterfaceApiError {
  return new BrasilInterfaceApiError("upstream", fn, `${fn}: ${what}`, { rule });
}

/** The fields of a request. The types do not stop a field it does not have in JavaScript (C-OPT-1). */
function fieldsOf<T extends object>(fn: string, given: T | null, names: readonly (keyof T)[]): T {
  if (typeof given !== "object" || given === null) {
    throw badArgument(fn, "request", "C-OPT-2", "the request must be an object");
  }
  const unknown = Object.keys(given).find((name) => !names.includes(name as keyof T));
  if (unknown !== undefined) {
    throw badArgument(fn, unknown, "C-OPT-1", `unknown field ${unknown}`);
  }
  return given;
}

function requireText(fn: string, rule: string, values: Record<string, unknown>): void {
  for (const [field, value] of Object.entries(values)) {
    if (trimmed(value) === "") {
      throw badArgument(fn, field, rule, `${field} must be text that is not blank`);
    }
  }
}

function requireVerifier(fn: string, verifier: string): void {
  if (typeof verifier !== "string" || !VERIFIER.test(verifier)) {
    throw badArgument(
      fn,
      "codeVerifier",
      "govbr.R3",
      "codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~",
    );
  }
}

/** The issuer with its final slash (govbr.R1). */
function issuerOf(fn: string, wanted: string | null | undefined): string {
  const given = wanted ?? PRODUCTION_ISSUER;
  const issuer = String(given).endsWith("/") ? given : `${given}/`;
  const port = Number(LOCAL_ISSUER.exec(issuer)?.groups?.["port"] ?? Number.NaN);
  if (issuer === PRODUCTION_ISSUER || issuer === STAGING_ISSUER || port <= 65_535) {
    return issuer;
  }
  throw badArgument(
    fn,
    "issuer",
    "govbr.R1",
    "issuer must be a gov.br issuer or http://127.0.0.1:<port>/",
  );
}

/** The address of the gov.br login page, with PKCE (govbr.R2, govbr.R3). Async, as WebCrypto is. */
export async function authorizationUrl(login: AuthorizationRequest): Promise<string> {
  const fn = "govbr.authorizationUrl";
  const given = fieldsOf(fn, login, AUTHORIZATION_FIELDS);
  const { clientId, redirectUri, state, nonce, codeVerifier } = given;
  const scope = given.scope ?? DEFAULT_SCOPE;
  const root = issuerOf(fn, given.issuer);
  requireText(fn, "govbr.R2", { clientId, redirectUri, state, nonce, scope });
  if (!scope.split(" ").includes("openid")) {
    throw badArgument(fn, "scope", "govbr.R2", "scope must include openid");
  }
  requireVerifier(fn, codeVerifier);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(codeVerifier));
  const query = new URLSearchParams({
    response_type: "code",
    client_id: clientId,
    scope,
    redirect_uri: redirectUri,
    nonce,
    state,
    code_challenge: base64url.encode(new Uint8Array(digest)),
    code_challenge_method: "S256",
  });
  return `${root}authorize?${query}`;
}

/** The bytes of the text in base64. One character at a time: as arguments, those of a long text overflow the stack. */
function base64(text: string): string {
  return btoa(
    Array.from(new TextEncoder().encode(text), (byte) => String.fromCharCode(byte)).join(""),
  );
}

/** Trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and returns who logged in. */
export async function exchangeCode(
  login: ExchangeRequest,
  options: Pick<ClientOptions, "timeout" | "userAgent"> = {},
): Promise<GovbrSession> {
  const fn = "govbr.exchangeCode";
  const { clientId, clientSecret, redirectUri, code, state, issuer, ...session } = fieldsOf(
    fn,
    login,
    EXCHANGE_FIELDS,
  );
  const { expectedState, expectedNonce, codeVerifier } = session;
  const root = issuerOf(fn, issuer);
  requireText(fn, "govbr.R4", {
    clientId,
    clientSecret,
    redirectUri,
    code,
    state,
    expectedState,
    expectedNonce,
  });
  requireVerifier(fn, codeVerifier);
  // The type stops only an object literal, and the client secret goes to this address (govbr.R1).
  const given = ((options as ClientOptions | null)?.baseUrl ?? null) !== null;
  const client = given ? null : clientOf(fn, root, options);
  // A getter may answer the second read with another address.
  if (client?.baseUrl !== root.slice(0, -1)) {
    throw badArgument(fn, "baseUrl", "govbr.R1", "baseUrl is not an option here: use issuer");
  }
  if (state !== expectedState) {
    throw badInput(fn, "state", "govbr.R4", "state is not the one of this session");
  }
  const reply = await request(client, "/token", {
    method: "POST",
    headers: {
      authorization: `Basic ${base64(`${clientId}:${clientSecret}`)}`,
      "content-type": "application/x-www-form-urlencoded",
    },
    body: new URLSearchParams({
      grant_type: "authorization_code",
      code,
      redirect_uri: redirectUri,
      code_verifier: codeVerifier,
    }).toString(),
    maxBody: MEBIBYTE,
    secret: true,
  });
  if (reply.status === 400) {
    throw badInput(fn, "code", "govbr.R5", "gov.br refused the code");
  }
  if (reply.status === 401 || reply.status === 403) {
    throw new BrasilInterfaceApiError("auth", fn, `${fn}: HTTP ${reply.status}`, {
      rule: "govbr.R5",
    });
  }
  const token = objectOf(fn, reply.status, reply.text)["id_token"];
  if (typeof token !== "string") {
    throw rejected(fn, "govbr.R5", "the reply has no id_token");
  }
  return sessionOf(
    await claimsOf(client, token, { issuer: root, clientId, nonce: expectedNonce }),
    root,
  );
}

/** The JSON object of a 200 reply, else `upstream` (govbr.R5). */
function objectOf(fn: string, status: number, text: string): Record<string, unknown> {
  if (status !== 200) {
    throw rejected(fn, "govbr.R5", `HTTP ${status}`);
  }
  const body = jsonOf(text);
  if (typeof body !== "object" || body === null) {
    throw rejected(fn, "govbr.R5", "the reply is not a JSON object");
  }
  return body as Record<string, unknown>;
}

type Claims = Record<string, unknown> & { sub: string; exp: number };

/** The claims of a token that passes every check of govbr.R6. `jose` checks all but `kid`, `azp`, `nonce` and a blank `sub`. */
async function claimsOf(
  client: Client,
  token: string,
  { issuer, clientId, nonce }: { issuer: string; clientId: string; nonce: string },
): Promise<Claims> {
  const { fn } = client;
  const keys = await request(client, "/jwk", { maxBody: MEBIBYTE, secret: true });
  const keySet = objectOf(fn, keys.status, keys.text);
  let claims: Record<string, unknown>;
  try {
    // With one key and no `kid`, jose would use that key: govbr.R6 wants the token to name it.
    if (typeof decodeProtectedHeader(token).kid !== "string") {
      throw rejected(fn, "govbr.R6", "the id_token names no key");
    }
    const { payload, key } = await jwtVerify(
      token,
      createLocalJWKSet(keySet as unknown as JSONWebKeySet),
      { algorithms: ["RS256"], issuer, audience: clientId, requiredClaims: ["exp"] },
    );
    // With the exponent 1, anyone can make a signature. This array has no leading zeros.
    const { publicExponent } = (key as { algorithm: { publicExponent: Uint8Array } }).algorithm;
    if (publicExponent.length === 1 && Number(publicExponent[0]) < 3) {
      throw rejected(fn, "govbr.R6", "the exponent of the key is too small");
    }
    claims = payload;
  } catch {
    // The errors of jose carry the claims, so none goes on as the cause (govbr.R8).
    throw rejected(fn, "govbr.R6", "the id_token did not pass the checks");
  }
  const { sub, azp } = claims;
  if (trimmed(sub) === "" || claims["nonce"] !== nonce || (azp !== undefined && azp !== clientId)) {
    throw rejected(fn, "govbr.R6", "the id_token did not pass the checks");
  }
  return claims as Claims;
}

function textOrNull(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}

function sessionOf(claims: Claims, issuer: string): GovbrSession {
  const { amr } = claims;
  const flag = claims["email_verified"];
  // String() turns the list ["true"] into "true".
  const verified = typeof flag === "object" ? null : String(flag);
  const reliability = claims["reliability_info"] as { level?: unknown } | null | undefined;
  return {
    sub: claims.sub,
    issuer,
    expiresAt: claims.exp,
    name: textOrNull(claims["name"]),
    email: textOrNull(claims["email"]),
    // The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7).
    emailVerified: verified === "true" || verified === "false" ? verified === "true" : null,
    amr: Array.isArray(amr) && amr.every((way) => typeof way === "string") ? amr : null,
    level: textOrNull(reliability?.level),
  };
}
