package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.GovbrServer.KEY;
import static br.com.brasilinterface.apis.GovbrServer.OTHER;
import static br.com.brasilinterface.apis.GovbrServer.REMOVED;
import static br.com.brasilinterface.apis.GovbrServer.b64;
import static br.com.brasilinterface.apis.GovbrServer.input;
import static br.com.brasilinterface.apis.GovbrServer.jwkOf;
import static br.com.brasilinterface.apis.GovbrServer.members;
import static br.com.brasilinterface.apis.GovbrServer.now;
import static br.com.brasilinterface.apis.GovbrServer.signed;
import static org.junit.jupiter.api.Assertions.assertEquals;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.HashMap;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

/** The checks of the ID token (govbr.R6) and what the session has of it (govbr.R7). */
class GovbrTokenTest {
  private static final Map<String, Object> NONE = Map.of();

  private final GovbrServer server;

  GovbrTokenTest() throws IOException {
    server = new GovbrServer();
  }

  @AfterEach
  void stop() {
    server.close();
  }

  private Govbr.Session exchange() {
    return Govbr.exchangeCode(server.request().build());
  }

  private void refused(String name) {
    assertEquals("UPSTREAM govbr.R6 -", GovbrTest.failure(this::exchange), name);
  }

  @Test
  void theSessionSaysWhoLoggedIn() {
    long exp = now() + 60;
    Map<String, Object> change =
        members(
            "exp",
            exp,
            "nbf",
            now() - 1,
            "iat",
            now() + 30,
            "azp",
            GovbrServer.CLIENT,
            "aud",
            List.of("another", GovbrServer.CLIENT),
            "name",
            "Pessoa Inventada",
            "email",
            "pessoa@example.com",
            "email_verified",
            "true",
            "amr",
            List.of("passwd", "captcha"),
            "reliability_info",
            Map.of("level", "gold"));
    server.serve(signed(KEY, NONE, server.claims(change)));
    assertEquals(
        new Govbr.Session(
            GovbrServer.PERSON,
            server.issuer(),
            exp,
            Optional.of("Pessoa Inventada"),
            Optional.of("pessoa@example.com"),
            Optional.of(true),
            Optional.of(List.of("passwd", "captcha")),
            Optional.of("gold")),
        exchange());
  }

  private void optional(
      Map<String, Object> change, Optional<Boolean> verified, Optional<String> level) {
    long exp = now() + 60;
    Map<String, Object> claims = server.claims(change);
    claims.put("exp", exp);
    server.serve(signed(KEY, NONE, claims));
    assertEquals(
        new Govbr.Session(
            GovbrServer.PERSON,
            server.issuer(),
            exp,
            Optional.empty(),
            Optional.empty(),
            verified,
            Optional.empty(),
            level),
        exchange());
  }

  @Test
  void anOptionalClaimOfAnotherTypeIsEmpty() {
    optional(NONE, Optional.empty(), Optional.empty());
    optional(members("email_verified", false), Optional.of(false), Optional.empty());
    optional(members("email_verified", "false"), Optional.of(false), Optional.empty());
    optional(members("email_verified", true), Optional.of(true), Optional.empty());
    optional(
        members("email_verified", 1, "name", 1, "amr", List.of(1), "reliability_info", null),
        Optional.empty(),
        Optional.empty());
    optional(
        members("amr", "passwd", "reliability_info", Map.of("level", "silver")),
        Optional.empty(),
        Optional.of("silver"));
  }

  @Test
  void tokensWithBadClaimsAreRefused() {
    Map<String, Map<String, Object>> changes = new HashMap<>();
    changes.put("wrong nonce", members("nonce", "nonce-2"));
    changes.put("no nonce", members("nonce", REMOVED));
    changes.put("wrong audience", members("aud", "another"));
    changes.put("no audience", members("aud", REMOVED));
    changes.put("audience list without the client", members("aud", List.of("another")));
    changes.put("wrong azp", members("azp", "another"));
    changes.put("null azp", members("azp", null));
    changes.put("wrong issuer", members("iss", "https://evil.example/"));
    changes.put("no issuer", members("iss", REMOVED));
    changes.put("issuer without its slash", members("iss", server.issuer().replaceAll("/$", "")));
    changes.put("expired", members("exp", now() - 1));
    changes.put("no exp", members("exp", REMOVED));
    changes.put("null exp", members("exp", null));
    changes.put("exp as text", members("exp", "9999999999"));
    changes.put("not valid yet", members("nbf", now() + 60));
    changes.put("not valid for ages", members("nbf", 1e300));
    changes.put("null nbf", members("nbf", null));
    changes.put("no sub", members("sub", REMOVED));
    changes.put("blank sub", members("sub", " "));
    changes.put("sub that is a number", members("sub", 191));
    changes.forEach(
        (name, change) -> {
          server.serve(signed(KEY, NONE, server.claims(change)));
          refused(name);
        });
  }

  @Test
  void tokensWithBadSignatureOrHeaderAreRefused() throws Exception {
    Map<String, Object> claims = server.claims(NONE);
    String[] parts = signed(KEY, NONE, claims).split("\\.", -1);
    String forged = GovbrServer.part(server.claims(members("sub", "00000000272")));
    Map<String, Object> addresses =
        members("jku", server.issuer() + "evil", "x5u", server.issuer() + "evil");
    Map<String, String> tokens = new HashMap<>();
    tokens.put("alg none", input(members("alg", "none"), claims) + ".");
    tokens.put("HS256 with the public key as the secret", signedWithPublicKey(claims));
    tokens.put("RS512", signed(KEY, members("alg", "RS512"), claims));
    tokens.put("unknown kid", signed(KEY, members("kid", "rsa2"), claims));
    tokens.put("no kid", signed(KEY, members("kid", REMOVED), claims));
    tokens.put("empty kid", signed(KEY, members("kid", ""), claims));
    tokens.put("kid that is a number", signed(KEY, members("kid", 1), claims));
    tokens.put("another key", signed(OTHER, NONE, claims));
    tokens.put("a key inside", signed(OTHER, members("jwk", jwkOf(OTHER, NONE)), claims));
    tokens.put("key addresses", signed(OTHER, addresses, claims));
    tokens.put("changed claims", parts[0] + "." + forged + "." + parts[2]);
    tokens.put("an unknown crit", signed(KEY, members("crit", List.of("exp")), claims));
    tokens.put("no signature", input(NONE, claims) + ".");
    tokens.put("no third part", input(NONE, claims));
    tokens.put("no token at all", "x");
    tokens.forEach(
        (name, token) -> {
          server.serve(token);
          refused(name);
        });
    assertEquals(
        List.of("GET /jwk", "POST /token"),
        server.requests.stream().map(GovbrServer.Seen::line).distinct().sorted().toList());
  }

  private static String signedWithPublicKey(Map<String, Object> claims) throws Exception {
    String pem =
        "-----BEGIN PUBLIC KEY-----\n"
            + Base64.getMimeEncoder(64, new byte[] {'\n'})
                .encodeToString(KEY.getPublic().getEncoded())
            + "\n-----END PUBLIC KEY-----\n";
    String text = input(members("alg", "HS256"), claims);
    Mac mac = Mac.getInstance("HmacSHA256");
    mac.init(new SecretKeySpec(pem.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
    return text + "." + b64(mac.doFinal(text.getBytes(StandardCharsets.UTF_8)));
  }

  @Test
  void keysInsideTheTokenAreIgnored() {
    Map<String, Object> header =
        members("jwk", jwkOf(OTHER, NONE), "jku", server.issuer() + "evil");
    server.serve(signed(KEY, header, server.claims(NONE)));
    assertEquals(GovbrServer.PERSON, exchange().sub());
    assertEquals(2, server.requests.size());
  }

  @Test
  void onlyAnRs256KeyOfTheListIsUsed() {
    server.serveKeys(
        List.of(
            members("kty", "NEW", "kid", "x"),
            jwkOf(OTHER, members("kid", "rsa0")),
            jwkOf(KEY, NONE)));
    assertEquals(GovbrServer.PERSON, exchange().sub());
    String key = GovbrServer.json(jwkOf(KEY, NONE));
    server.jwk.set(
        new GovbrServer.Canned(
            200, "{\"keys\":[null,5,{\"kty\":\"RSA\",\"kid\":\"rsa1\",\"use\":1}," + key + "]}"));
    assertEquals(GovbrServer.PERSON, exchange().sub());
    server.serveKeys(List.of(jwkOf(OTHER, members("use", "enc")), jwkOf(KEY, NONE)));
    assertEquals(GovbrServer.PERSON, exchange().sub());
    server.serveKeys(List.of(jwkOf(KEY, NONE), jwkOf(KEY, NONE)));
    refused("two keys of one name");
    server.serveKeys(List.of());
    refused("no keys");
    server.serveKeys(List.of(jwkOf(KEY, members("kid", REMOVED))));
    refused("a key with no name");
    server.serveKeys(List.of(jwkOf(KEY, members("use", "enc"))));
    refused("a key to encrypt");
    server.serveKeys(List.of(jwkOf(KEY, members("alg", "RS512"))));
    refused("a key for RS512");
    server.serveKeys(List.of(members("kty", "oct", "kid", "rsa1", "k", b64(new byte[32]))));
    refused("a shared secret");
    server.jwk.set(new GovbrServer.Canned(200, "{}"));
    refused("no list");
    server.jwk.set(new GovbrServer.Canned(200, "{\"keys\":1}"));
    refused("a list of the wrong shape");
  }

  @Test
  void keysWithTheExponent1AreRefused() throws GeneralSecurityException {
    // With that exponent, the padded hash is its own signature.
    String text = input(NONE, server.claims(NONE));
    byte[] hash =
        MessageDigest.getInstance("SHA-256").digest(text.getBytes(StandardCharsets.UTF_8));
    String padded =
        "0001"
            + "ff".repeat(202)
            + "003031300d060960864801650304020105000420"
            + HexFormat.of().formatHex(hash);
    server.serve(text + "." + b64(HexFormat.of().parseHex(padded)));
    server.serveKeys(List.of(jwkOf(KEY, members("e", "AQ"))));
    refused("the exponent 1");
  }

  @Test
  void keysUnder2048BitsAreRefused() {
    // An invented RSA key of 2047 bits, public part only, and its signature of a token that is good
    // but for the key.
    String modulus =
        "W4lr1GTCRD6_HhIH57neSHq3yKhsN_ZeVQHjBQh6i-"
            + "iE4CsUU9710dhdY1Bw4RdH_UA7NCohxstqvPukUiHJDjo6nAvOJfU6OoWh2_B2FttddBXp7ImiGxd0ms"
            + "zcFrmX-yOj31EvAjzLkKlxzXvohzywsrN8seu_HtCrWjw3AQWPZcZ_XZS-doNyakVATAnQZgGkzSB7gc"
            + "lSCS0lfR4mRExX9i-BX9nqHJG3zcJdCo-7KDSEZQKdm_tJVov5EEybRhW2YCmOZ-"
            + "PbeKqOfTiY6OhNPMIFV3ISG44XyVRKwVOThvxglMyP3wl67NXoqaLoUDkfXapZ1-AkILLOFTmOIQ";
    String signature =
        "SUSQ03FcZWA8PmfFJPfVdM_DZ4v4hRzMXypjs1BInTsn8RWRu0b9OEWBfTrpL0v4zSjizWgxe2IBRefk"
            + "IjC3RnYG-hGSYjBkAwGOY5dhMjYEoYfoxMl9qdOSKegHIIxqrHACDNMGLwd43gkkuDw34qd5k7dKSX6N"
            + "nbwowuqUVZ3P2XEt0IeHK07ULxt9LSf-EOF9GdEcLsRVzo2Ma-"
            + "foOeCIxC3Cm5R7OseHxYuXuzpCGcNOmo51yLfl6pgTHfACkadiTz--"
            + "IYzyauZ1Yov9J3D2RllyYF59obWYdaxOGSr8ARzpfYHAip82oEsw-lX-_0mIwcRRUUG0zPsDXmJZJQ";
    String payload =
        "{\"iss\":\"http://127.0.0.1:9/\",\"aud\":\"test-client.example\",\"sub\":\"00000000191\","
            + "\"nonce\":\"nonce-1\",\"exp\":4102444800}";
    String token =
        b64("{\"alg\":\"RS256\",\"kid\":\"rsa1\"}".getBytes(StandardCharsets.UTF_8))
            + "."
            + b64(payload.getBytes(StandardCharsets.UTF_8))
            + "."
            + signature;
    byte[] plain = Base64.getUrlDecoder().decode(modulus);
    byte[] padded = new byte[plain.length + 64];
    System.arraycopy(plain, 0, padded, 64, plain.length);
    GovbrToken.Expected expected =
        new GovbrToken.Expected("http://127.0.0.1:9/", "test-client.example", "nonce-1");
    for (String n : List.of(modulus, b64(padded))) {
      String keys =
          "{\"keys\":[{\"kty\":\"RSA\",\"kid\":\"rsa1\",\"e\":\"AQAB\",\"n\":\"" + n + "\"}]}";
      assertEquals(Optional.empty(), GovbrToken.sessionOf(token, keys, expected));
    }
  }
}
