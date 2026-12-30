import { createHash, createPublicKey, verify as cryptoVerify } from "node:crypto";

/**
 * gov.br Login Único OIDC client.
 *
 * Public bodies only: per https://manual-roteiro-integracao-login-unico.servicos.gov.br/,
 * only Brazilian public administration bodies and state-owned companies may register an
 * application with gov.br. Private companies cannot use Login Único.
 */

export const PRODUCTION_ISSUER = "https://sso.acesso.gov.br";
export const STAGING_ISSUER = "https://sso.staging.acesso.gov.br";

export type GovbrErrorKind = "invalid_input" | "invalid_argument" | "network";

export class GovbrError extends Error {
  readonly kind: GovbrErrorKind;
  readonly functionName: string;
  readonly rule: string;
  readonly field?: string;

  constructor(
    kind: GovbrErrorKind,
    functionName: string,
    message: string,
    rule: string,
    field?: string,
  ) {
    super(message);
    this.name = "GovbrError";
    this.kind = kind;
    this.functionName = functionName;
    this.rule = rule;
    this.field = field;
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

function validateIssuer(
  issuer: string | undefined,
  allowInsecureLocalhost: boolean | undefined,
  fn: string,
): string {
  const raw = (issuer ?? PRODUCTION_ISSUER).replace(/\/+$/, "");
  let parsed: URL;
  try {
    parsed = new URL(raw);
  } catch {
    throw new GovbrError("invalid_argument", fn, "issuer must be a valid URL", "govbr.R1", "issuer");
  }
  if (parsed.protocol === "https:") {
    return raw;
  }
  if (
    parsed.protocol === "http:" &&
    allowInsecureLocalhost === true &&
    (parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost")
  ) {
    return raw;
  }
  throw new GovbrError(
    "invalid_argument",
    fn,
    "issuer must use HTTPS (or http://127.0.0.1 with allowInsecureLocalhost)",
    "govbr.R1",
    "issuer",
  );
}

function requireNonEmpty(value: string | undefined, field: string, fn: string, rule: string): string {
  if (!value || value.trim().length === 0) {
    throw new GovbrError("invalid_input", fn, `${field} must not be empty`, rule, field);
  }
  return value;
}

/** Build a PKCE S256 code_challenge from a code_verifier. */
export function pkceChallengeS256(codeVerifier: string): string {
  requireNonEmpty(codeVerifier, "codeVerifier", "govbr.pkceChallengeS256", "govbr.R2");
  return createHash("sha256").update(codeVerifier, "ascii").digest("base64url");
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

interface JwkKey {
  kty: string;
  kid?: string;
  n?: string;
  e?: string;
  alg?: string;
  use?: string;
}

function decodeBase64UrlJson(segment: string): Record<string, unknown> {
  const raw = Buffer.from(segment, "base64url").toString("utf8");
  return JSON.parse(raw) as Record<string, unknown>;
}

/**
 * Exchange an authorization code + PKCE verifier at `<issuer>/token`,
 * verify the RS256 `id_token` against `<issuer>/jwk`, and return verified claims.
 */
export async function exchangeCode(request: GovbrExchangeRequest): Promise<GovbrSession> {
  const fn = "govbr.exchangeCode";
  const issuer = validateIssuer(request.issuer, request.allowInsecureLocalhost, fn);
  const clientId = requireNonEmpty(request.clientId, "clientId", fn, "govbr.R3");
  const clientSecret = requireNonEmpty(request.clientSecret, "clientSecret", fn, "govbr.R3");
  const redirectUri = requireNonEmpty(request.redirectUri, "redirectUri", fn, "govbr.R3");
  const code = requireNonEmpty(request.code, "code", fn, "govbr.R3");
  const codeVerifier = requireNonEmpty(request.codeVerifier, "codeVerifier", fn, "govbr.R3");
  const expectedNonce = requireNonEmpty(request.expectedNonce, "expectedNonce", fn, "govbr.R4");

  const basic = Buffer.from(`${clientId}:${clientSecret}`, "utf8").toString("base64");
  const body = new URLSearchParams({
    grant_type: "authorization_code",
    code,
    redirect_uri: redirectUri,
    code_verifier: codeVerifier,
  });

  let tokenResp: Response;
  try {
    tokenResp = await fetch(`${issuer}/token`, {
      method: "POST",
      headers: {
        authorization: `Basic ${basic}`,
        "content-type": "application/x-www-form-urlencoded",
      },
      body: body.toString(),
    });
  } catch {
    throw new GovbrError("network", fn, "failed to reach token endpoint", "govbr.R3");
  }
  if (!tokenResp.ok) {
    throw new GovbrError("invalid_input", fn, `token endpoint returned HTTP ${tokenResp.status}`, "govbr.R3");
  }

  let tokenJson: Record<string, unknown>;
  try {
    tokenJson = (await tokenResp.json()) as Record<string, unknown>;
  } catch {
    throw new GovbrError("invalid_input", fn, "invalid JSON from token endpoint", "govbr.R3");
  }
  const idToken = tokenJson.id_token;
  if (typeof idToken !== "string" || idToken.split(".").length !== 3) {
    throw new GovbrError("invalid_input", fn, "missing or malformed id_token", "govbr.R4");
  }

  const [headerB64, payloadB64, sigB64] = idToken.split(".");
  let header: Record<string, unknown>;
  let payload: Record<string, unknown>;
  try {
    header = decodeBase64UrlJson(headerB64);
    payload = decodeBase64UrlJson(payloadB64);
  } catch {
    throw new GovbrError("invalid_input", fn, "malformed id_token JSON", "govbr.R4");
  }

  if (header.alg !== "RS256") {
    throw new GovbrError("invalid_input", fn, "id_token alg must be RS256", "govbr.R4");
  }

  let jwkResp: Response;
  try {
    jwkResp = await fetch(`${issuer}/jwk`);
  } catch {
    throw new GovbrError("network", fn, "failed to reach jwk endpoint", "govbr.R4");
  }
  if (!jwkResp.ok) {
    throw new GovbrError("invalid_input", fn, `jwk endpoint returned HTTP ${jwkResp.status}`, "govbr.R4");
  }
  let keys: JwkKey[];
  try {
    const jwkDoc = (await jwkResp.json()) as { keys?: JwkKey[] };
    keys = Array.isArray(jwkDoc.keys) ? jwkDoc.keys : [];
  } catch {
    throw new GovbrError("invalid_input", fn, "invalid JSON from jwk endpoint", "govbr.R4");
  }

  const kid = typeof header.kid === "string" ? header.kid : undefined;
  const matching = keys.filter((k) => k.kty === "RSA" && (!kid || k.kid === kid));
  if (matching.length === 0) {
    throw new GovbrError("invalid_input", fn, "no matching RSA JWK found for id_token", "govbr.R4");
  }

  const signingInput = Buffer.from(`${headerB64}.${payloadB64}`, "ascii");
  const sigBytes = Buffer.from(sigB64, "base64url");
  let verified = false;
  for (const jwk of matching) {
    try {
      const pub = createPublicKey({ key: jwk as unknown as JsonWebKey, format: "jwk" });
      if (cryptoVerify("RSA-SHA256", signingInput, pub, sigBytes)) {
        verified = true;
        break;
      }
    } catch {
      // Try next key
    }
  }
  if (!verified) {
    throw new GovbrError("invalid_input", fn, "id_token signature verification failed", "govbr.R4");
  }

  const now = request.nowEpochSeconds ?? Math.floor(Date.now() / 1000);
  if (payload.iss !== issuer) {
    throw new GovbrError("invalid_input", fn, "id_token issuer mismatch", "govbr.R4");
  }
  const aud = payload.aud;
  const audOk = aud === clientId || (Array.isArray(aud) && aud.includes(clientId));
  if (!audOk) {
    throw new GovbrError("invalid_input", fn, "id_token audience mismatch", "govbr.R4");
  }
  if (payload.nonce !== expectedNonce) {
    throw new GovbrError("invalid_input", fn, "id_token nonce mismatch", "govbr.R4");
  }
  if (typeof payload.exp !== "number" || payload.exp <= now) {
    throw new GovbrError("invalid_input", fn, "id_token is expired", "govbr.R4");
  }
  if (typeof payload.sub !== "string" || payload.sub.length === 0) {
    throw new GovbrError("invalid_input", fn, "id_token missing sub claim", "govbr.R4");
  }

  return {
    sub: payload.sub,
    name: typeof payload.name === "string" ? payload.name : undefined,
    email: typeof payload.email === "string" ? payload.email : undefined,
    emailVerified: typeof payload.email_verified === "boolean" ? payload.email_verified : undefined,
    amr: Array.isArray(payload.amr) ? payload.amr.filter((x): x is string => typeof x === "string") : undefined,
    issuer,
    expiresAt: payload.exp,
  };
}
