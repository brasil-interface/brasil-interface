/**
 * gov.br Login Único OIDC client.
 *
 * Public bodies only: per https://manual-roteiro-integracao-login-unico.servicos.gov.br/,
 * only Brazilian public administration bodies and state-owned companies may register an
 * application with gov.br. Private companies cannot use Login Único.
 */

export const PRODUCTION_ISSUER = "https://sso.acesso.gov.br";
export const STAGING_ISSUER = "https://sso.staging.acesso.gov.br";

const TRAILING_SLASHES = /\/+$/u;

export type GovbrErrorKind = "invalid_input" | "invalid_argument" | "network";

export interface GovbrErrorInit {
  kind: GovbrErrorKind;
  functionName: string;
  message: string;
  rule: string;
  field?: string;
}

export class GovbrError extends Error {
  readonly kind: GovbrErrorKind;
  readonly functionName: string;
  readonly rule: string;
  readonly field?: string | undefined;

  constructor(init: GovbrErrorInit) {
    super(init.message);
    this.name = "GovbrError";
    this.kind = init.kind;
    this.functionName = init.functionName;
    this.rule = init.rule;
    this.field = init.field;
  }
}

export interface GovbrAuthUrlRequest {
  clientId: string;
  redirectUri: string;
  scope: string;
  state: string;
  nonce: string;
  codeChallenge: string;
  issuer?: string;
  allowInsecureLocalhost?: boolean;
}

export interface GovbrAuthUrlResult {
  url: string;
  issuer: string;
  state: string;
  nonce: string;
}

export interface GovbrExchangeRequest {
  clientId: string;
  clientSecret: string;
  redirectUri: string;
  code: string;
  codeVerifier: string;
  expectedNonce: string;
  issuer?: string;
  allowInsecureLocalhost?: boolean;
  nowEpochSeconds?: number;
}

export interface GovbrSession {
  sub: string;
  name?: string;
  email?: string;
  emailVerified?: boolean;
  amr?: string[];
  issuer: string;
  expiresAt: number;
}

function fail(init: GovbrErrorInit): never {
  throw new GovbrError(init);
}

function validateIssuer(
  issuer: string | undefined,
  allowInsecureLocalhost: boolean | undefined,
  functionName: string,
): string {
  const raw = (issuer ?? PRODUCTION_ISSUER).replace(TRAILING_SLASHES, "");
  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    fail({
      kind: "invalid_argument",
      functionName,
      message: "issuer must be a valid URL",
      rule: "govbr.R1",
      field: "issuer",
    });
  }
  const isLocal =
    parsed.protocol === "http:" &&
    allowInsecureLocalhost === true &&
    (parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost");
  if (parsed.protocol === "https:" || isLocal) {
    return raw;
  }
  fail({
    kind: "invalid_argument",
    functionName,
    message: "issuer must use HTTPS (or http://127.0.0.1 with allowInsecureLocalhost)",
    rule: "govbr.R1",
    field: "issuer",
  });
}

function requireNonEmpty(
  value: string | undefined,
  field: string,
  functionName: string,
  rule: string,
): string {
  if (!value || value.trim().length === 0) {
    fail({
      kind: "invalid_input",
      functionName,
      message: `${field} must not be empty`,
      rule,
      field,
    });
  }
  return value;
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let bin = "";
  for (const b of bytes) {
    bin += String.fromCharCode(b);
  }
  return btoa(bin).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function base64UrlToBytes(input: string): Uint8Array<ArrayBuffer> {
  const pad = input.length % 4 === 0 ? "" : "=".repeat(4 - (input.length % 4));
  const b64 = input.replaceAll("-", "+").replaceAll("_", "/") + pad;
  const bin = atob(b64);
  const buf = new ArrayBuffer(bin.length);
  const out = new Uint8Array(buf);
  for (let i = 0; i < bin.length; i += 1) {
    out[i] = bin.charCodeAt(i);
  }
  return out;
}

function decodeJwtPart(segment: string): Record<string, unknown> {
  const text = new TextDecoder().decode(base64UrlToBytes(segment));
  return JSON.parse(text) as Record<string, unknown>;
}

/** Build a PKCE S256 code_challenge from a code_verifier using WebCrypto SHA-256. */
export async function pkceChallengeS256(codeVerifier: string): Promise<string> {
  requireNonEmpty(codeVerifier, "codeVerifier", "govbr.pkceChallengeS256", "govbr.R2");
  const digest = await globalThis.crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(codeVerifier),
  );
  return bytesToBase64Url(new Uint8Array(digest));
}

/** Build the gov.br Login Único OIDC Authorization Code + PKCE URL. */
export function authorizationUrl(request: GovbrAuthUrlRequest): GovbrAuthUrlResult {
  const fn = "govbr.authorizationUrl";
  const issuer = validateIssuer(request.issuer, request.allowInsecureLocalhost, fn);
  const clientId = requireNonEmpty(request.clientId, "clientId", fn, "govbr.R2");
  const redirectUri = requireNonEmpty(request.redirectUri, "redirectUri", fn, "govbr.R2");
  const scope = requireNonEmpty(request.scope, "scope", fn, "govbr.R2");
  const state = requireNonEmpty(request.state, "state", fn, "govbr.R2");
  const nonce = requireNonEmpty(request.nonce, "nonce", fn, "govbr.R2");
  const codeChallenge = requireNonEmpty(request.codeChallenge, "codeChallenge", fn, "govbr.R2");

  const url = new URL(`${issuer}/authorize`);
  url.searchParams.set("response_type", "code");
  url.searchParams.set("client_id", clientId);
  url.searchParams.set("scope", scope);
  url.searchParams.set("redirect_uri", redirectUri);
  url.searchParams.set("nonce", nonce);
  url.searchParams.set("state", state);
  url.searchParams.set("code_challenge", codeChallenge);
  url.searchParams.set("code_challenge_method", "S256");

  return { url: url.toString(), issuer, state, nonce };
}

async function fetchIdToken(issuer: string, request: GovbrExchangeRequest): Promise<string> {
  const fn = "govbr.exchangeCode";
  const basic = btoa(`${request.clientId}:${request.clientSecret}`);
  const body = new URLSearchParams({
    grant_type: "authorization_code",
    code: request.code,
    redirect_uri: request.redirectUri,
    code_verifier: request.codeVerifier,
  });
  let resp: Response;
  try {
    resp = await fetch(`${issuer}/token`, {
      method: "POST",
      headers: {
        authorization: `Basic ${basic}`,
        "content-type": "application/x-www-form-urlencoded",
      },
      body: body.toString(),
    });
  } catch {
    fail({
      kind: "network",
      functionName: fn,
      message: "failed to reach token endpoint",
      rule: "govbr.R3",
    });
  }
  if (!resp.ok) {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: `token endpoint returned HTTP ${resp.status}`,
      rule: "govbr.R3",
    });
  }
  const json = (await resp.json()) as Record<string, unknown>;
  const idToken = json["id_token"];
  if (typeof idToken !== "string" || idToken.split(".").length !== 3) {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: "missing or malformed id_token",
      rule: "govbr.R4",
    });
  }
  return idToken;
}

async function verifySignature(
  issuer: string,
  header: Record<string, unknown>,
  signingInput: string,
  sigB64: string,
): Promise<void> {
  const fn = "govbr.exchangeCode";
  if (header["alg"] !== "RS256") {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: "id_token alg must be RS256",
      rule: "govbr.R4",
    });
  }
  let jwkResp: Response;
  try {
    jwkResp = await fetch(`${issuer}/jwk`);
  } catch {
    fail({
      kind: "network",
      functionName: fn,
      message: "failed to reach jwk endpoint",
      rule: "govbr.R4",
    });
  }
  if (!jwkResp.ok) {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: `jwk endpoint returned HTTP ${jwkResp.status}`,
      rule: "govbr.R4",
    });
  }
  const jwkDoc = (await jwkResp.json()) as {
    keys?: Array<Record<string, unknown> & { kty?: string; kid?: string }>;
  };
  const kid = typeof header["kid"] === "string" ? header["kid"] : undefined;
  const keys = (Array.isArray(jwkDoc.keys) ? jwkDoc.keys : []).filter(
    (k) => k.kty === "RSA" && (!kid || k.kid === kid),
  );
  const sigBytes = base64UrlToBytes(sigB64);
  const dataBytes = new TextEncoder().encode(signingInput);
  for (const jwk of keys) {
    try {
      const key = await globalThis.crypto.subtle.importKey(
        "jwk",
        jwk,
        { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
        false,
        ["verify"],
      );
      if (await globalThis.crypto.subtle.verify("RSASSA-PKCS1-v1_5", key, sigBytes, dataBytes)) {
        return;
      }
    } catch {
      // Try next JWK
    }
  }
  fail({
    kind: "invalid_input",
    functionName: fn,
    message: "id_token signature verification failed",
    rule: "govbr.R4",
  });
}

function extractSession(
  payload: Record<string, unknown>,
  issuer: string,
  request: GovbrExchangeRequest,
): GovbrSession {
  const fn = "govbr.exchangeCode";
  const now = request.nowEpochSeconds ?? Math.floor(Date.now() / 1000);
  const { aud, exp, iss, nonce, sub } = payload;
  const audOk = aud === request.clientId || (Array.isArray(aud) && aud.includes(request.clientId));
  if (iss !== issuer || !audOk || nonce !== request.expectedNonce) {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: "id_token claims mismatch",
      rule: "govbr.R4",
    });
  }
  if (typeof exp !== "number" || exp <= now || typeof sub !== "string" || sub.length === 0) {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: "id_token expired or missing sub",
      rule: "govbr.R4",
    });
  }
  const name = payload["name"];
  const email = payload["email"];
  const emailVerified = payload["email_verified"];
  const amr = payload["amr"];
  return {
    sub,
    ...(typeof name === "string" ? { name } : {}),
    ...(typeof email === "string" ? { email } : {}),
    ...(typeof emailVerified === "boolean" ? { emailVerified } : {}),
    ...(Array.isArray(amr) ? { amr: amr.filter((x): x is string => typeof x === "string") } : {}),
    issuer,
    expiresAt: exp,
  };
}

/**
 * Exchange an authorization code + PKCE verifier at `<issuer>/token`,
 * verify the RS256 `id_token` against `<issuer>/jwk`, and return verified claims.
 */
export async function exchangeCode(request: GovbrExchangeRequest): Promise<GovbrSession> {
  const fn = "govbr.exchangeCode";
  const issuer = validateIssuer(request.issuer, request.allowInsecureLocalhost, fn);
  requireNonEmpty(request.clientId, "clientId", fn, "govbr.R3");
  requireNonEmpty(request.clientSecret, "clientSecret", fn, "govbr.R3");
  requireNonEmpty(request.redirectUri, "redirectUri", fn, "govbr.R3");
  requireNonEmpty(request.code, "code", fn, "govbr.R3");
  requireNonEmpty(request.codeVerifier, "codeVerifier", fn, "govbr.R3");
  requireNonEmpty(request.expectedNonce, "expectedNonce", fn, "govbr.R4");

  const idToken = await fetchIdToken(issuer, request);
  const parts = idToken.split(".");
  const headerB64 = parts[0] ?? "";
  const payloadB64 = parts[1] ?? "";
  const sigB64 = parts[2] ?? "";
  let header: Record<string, unknown>;
  let payload: Record<string, unknown>;
  try {
    header = decodeJwtPart(headerB64);
    payload = decodeJwtPart(payloadB64);
  } catch {
    fail({
      kind: "invalid_input",
      functionName: fn,
      message: "malformed id_token JSON",
      rule: "govbr.R4",
    });
  }
  await verifySignature(issuer, header, `${headerB64}.${payloadB64}`, sigB64);
  return extractSession(payload, issuer, request);
}
