import { createHash, generateKeyPairSync, sign as cryptoSign } from "node:crypto";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import {
  authorizationUrl,
  exchangeCode,
  GovbrError,
  pkceChallengeS256,
} from "../src/domains/govbr.js";

function b64u(obj: unknown): string {
  return Buffer.from(JSON.stringify(obj), "utf8").toString("base64url");
}

describe("govbr OIDC client against local fake server", () => {
  const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const pubJwk = {
    ...publicKey.export({ format: "jwk" }),
    kid: "fake-kid-1",
    use: "sig",
    alg: "RS256",
  };
  let server: Server;
  let issuer = "";
  let mode: "ok" | "bad_sig" | "alg_none" | "wrong_nonce" | "expired" = "ok";
  let lastChallenge = "";
  let lastNonce = "";

  beforeAll(async () => {
    server = createServer((req, res) => {
      const u = new URL(req.url ?? "/", "http://127.0.0.1");
      if (u.pathname === "/jwk") {
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({ keys: [pubJwk] }));
        return;
      }
      if (u.pathname === "/token" && req.method === "POST") {
        const chunks: Buffer[] = [];
        req.on("data", (c: Buffer) => chunks.push(c));
        req.on("end", () => {
          const params = new URLSearchParams(Buffer.concat(chunks).toString("utf8"));
          const verifier = params.get("code_verifier") ?? "";
          const calc = createHash("sha256").update(verifier, "ascii").digest("base64url");
          if (calc !== lastChallenge) {
            res.writeHead(400, { "content-type": "application/json" });
            res.end(JSON.stringify({ error: "invalid_grant" }));
            return;
          }
          const now = 1_800_000_000;
          const header =
            mode === "alg_none"
              ? { alg: "none", typ: "JWT" }
              : { alg: "RS256", typ: "JWT", kid: "fake-kid-1" };
          const payload = {
            iss: issuer,
            sub: "12345678909",
            aud: "test-client",
            nonce: mode === "wrong_nonce" ? "wrong-nonce" : lastNonce,
            exp: mode === "expired" ? now - 10 : now + 300,
            iat: now,
            name: "TEST-ONLY Maria Silva",
            email: "maria@example.test",
            email_verified: true,
            amr: ["passwd", "ouro"],
          };
          const signingInput = `${b64u(header)}.${b64u(payload)}`;
          let sig = cryptoSign(
            "RSA-SHA256",
            Buffer.from(signingInput, "ascii"),
            privateKey,
          ).toString("base64url");
          if (mode === "bad_sig") {
            sig = `AAAA${sig.slice(4)}`;
          }
          res.writeHead(200, { "content-type": "application/json" });
          res.end(
            JSON.stringify({
              access_token: "fake-at",
              token_type: "Bearer",
              id_token: `${signingInput}.${sig}`,
            }),
          );
        });
        return;
      }
      res.writeHead(404);
      res.end();
    });
    await new Promise<void>((resolve) => {
      server.listen(0, "127.0.0.1", () => {
        const addr = server.address() as AddressInfo;
        issuer = `http://127.0.0.1:${addr.port}`;
        resolve();
      });
    });
  });

  afterAll(async () => {
    await new Promise<void>((resolve) => server.close(() => resolve()));
  });

  it("builds PKCE S256 URL and exchanges code with verified RS256 id_token", async () => {
    mode = "ok";
    const verifier = "test-only-pkce-verifier-0123456789abcdef";
    const challenge = await pkceChallengeS256(verifier);
    lastChallenge = challenge;
    lastNonce = "nonce-123";

    const auth = authorizationUrl({
      clientId: "test-client",
      redirectUri: "http://127.0.0.1/cb",
      scope: "openid email profile",
      state: "state-123",
      nonce: lastNonce,
      codeChallenge: challenge,
      issuer,
      allowInsecureLocalhost: true,
    });
    expect(auth.url).toContain("code_challenge_method=S256");

    const session = await exchangeCode({
      clientId: "test-client",
      clientSecret: "test-secret-do-not-leak",
      redirectUri: "http://127.0.0.1/cb",
      code: "fake-code",
      codeVerifier: verifier,
      expectedNonce: lastNonce,
      issuer,
      allowInsecureLocalhost: true,
      nowEpochSeconds: 1_800_000_000,
    });
    expect(session.sub).toBe("12345678909");
    expect(session.name).toBe("TEST-ONLY Maria Silva");
    expect(session.amr).toEqual(["passwd", "ouro"]);
  });

  it("rejects non-HTTPS issuer unless allowInsecureLocalhost is set", () => {
    expect(() =>
      authorizationUrl({
        clientId: "c",
        redirectUri: "https://app.example/cb",
        scope: "openid",
        state: "s",
        nonce: "n",
        codeChallenge: "ch",
        issuer: "http://127.0.0.1:9999",
      }),
    ).toThrow(GovbrError);
  });

  it("rejects tampered signature, alg=none, wrong nonce, expired token", async () => {
    const verifier = "test-only-pkce-verifier-0123456789abcdef";
    lastChallenge = await pkceChallengeS256(verifier);
    lastNonce = "nonce-abc";
    const secret = "super-secret-client-secret-999";

    for (const badMode of ["bad_sig", "alg_none", "wrong_nonce", "expired"] as const) {
      mode = badMode;
      await expect(
        exchangeCode({
          clientId: "test-client",
          clientSecret: secret,
          redirectUri: "http://127.0.0.1/cb",
          code: "fake-code",
          codeVerifier: verifier,
          expectedNonce: lastNonce,
          issuer,
          allowInsecureLocalhost: true,
          nowEpochSeconds: 1_800_000_000,
        }),
      ).rejects.toThrow(GovbrError);
    }
  });
});
