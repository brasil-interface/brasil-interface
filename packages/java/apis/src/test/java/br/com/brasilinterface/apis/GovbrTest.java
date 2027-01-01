package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.io.PrintWriter;
import java.io.StringWriter;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.junit.jupiter.params.provider.ValueSource;

/** The gov.br login address, and the requests that trade the code, against a loopback server. */
class GovbrTest {
  private static final List<String> SECRETS =
      List.of(
          "invented-secret",
          "invented-code",
          GovbrServer.VERIFIER,
          "state-1",
          "nonce-1",
          GovbrServer.PERSON,
          "eyJ");

  private static AuthorizationRequest.Builder login() {
    return AuthorizationRequest.builder()
        .clientId(GovbrServer.CLIENT)
        .redirectUri("https://app.example/back?a=1&b=2")
        .state("state-1")
        .nonce("nonce-1")
        .codeVerifier(GovbrServer.VERIFIER);
  }

  private static Map<String, String> fields(String form) {
    Map<String, String> out = new HashMap<>();
    for (String pair : form.split("&", -1)) {
      String[] parts = pair.split("=", 2);
      out.put(parts[0], URLDecoder.decode(parts[1], StandardCharsets.UTF_8));
    }
    return out;
  }

  /**
   * Kind, rule and field of the error, after a check that nothing secret is in it or in its causes
   * (govbr.R8).
   */
  static String failure(Executable call) {
    BrasilInterfaceApiException error = assertThrows(BrasilInterfaceApiException.class, call);
    StringWriter shown = new StringWriter();
    error.printStackTrace(new PrintWriter(shown));
    for (String secret : SECRETS) {
      assertFalse(shown.toString().contains(secret), "the error shows a secret");
    }
    return error.getKind() + " " + error.getRule() + " " + error.getField().orElse("-");
  }

  @Test
  void theAddressHasTheChallengeAndNotTheVerifier() {
    String url = Govbr.authorizationUrl(login().build());
    String[] parts = url.split("\\?", 2);
    assertEquals("https://sso.acesso.gov.br/authorize", parts[0]);
    assertEquals(
        Map.of(
            "response_type", "code",
            "client_id", GovbrServer.CLIENT,
            "scope", "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken",
            "redirect_uri", "https://app.example/back?a=1&b=2",
            "nonce", "nonce-1",
            "state", "state-1",
            "code_challenge", Govbr.digestOf("SHA-256", GovbrServer.VERIFIER),
            "code_challenge_method", "S256"),
        fields(parts[1]));
    assertFalse(url.contains(GovbrServer.VERIFIER));
    assertEquals(url, Govbr.authorizationUrl(login().scope(null).issuer(null).build()));
  }

  @Test
  void theChallengeIsTheOneOfRfc7636AppendixB() {
    String verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
    assertTrue(
        Govbr.authorizationUrl(login().codeVerifier(verifier).build())
            .contains("code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM&"));
    assertThrows(IllegalStateException.class, () -> Govbr.digestOf("no such hash", verifier));
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "https://sso.staging.acesso.gov.br/",
        "https://sso.staging.acesso.gov.br",
        "http://127.0.0.1:8080",
        "http://127.0.0.1:65535/"
      })
  void theClosedListOfIssuersIsTaken(String given) {
    String root = given.endsWith("/") ? given : given + "/";
    String url = Govbr.authorizationUrl(login().issuer(given).build());
    assertTrue(url.startsWith(root + "authorize?"), url);
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        "http://sso.acesso.gov.br/",
        "https://sso.acesso.gov.br//",
        "https://sso.acesso.gov.br/\n",
        "http://127.0.0.1:8080/\n",
        "https://sso.acesso.gov.br.evil.example/",
        "https://user@sso.acesso.gov.br/",
        "http://localhost:8080/",
        "http://127.0.0.1/",
        "http://127.0.0.1:0/",
        "http://127.0.0.1:65536/",
        "http://127.0.0.1:8080@evil.example/",
        "http://127.0.0.1:8080/x/",
        "https://127.0.0.1:8080/"
      })
  void anyOtherIssuerIsRefused(String given) {
    String want = "INVALID_ARGUMENT govbr.R1 issuer";
    assertEquals(want, failure(() -> Govbr.authorizationUrl(login().issuer(given).build())));
    ExchangeRequest request = ExchangeRequest.builder().issuer(null).issuer(given).build();
    assertEquals(want, failure(() -> Govbr.exchangeCode(request)));
  }

  private static void refused(String rule, String field, AuthorizationRequest.Builder request) {
    assertEquals(
        "INVALID_ARGUMENT " + rule + " " + field,
        failure(() -> Govbr.authorizationUrl(request.build())));
  }

  @Test
  void badValuesOfTheAddressAreRefused() {
    refused("govbr.R2", "clientId", login().clientId(" "));
    refused("govbr.R2", "redirectUri", login().redirectUri(""));
    refused("govbr.R2", "state", login().state(""));
    refused("govbr.R2", "nonce", login().nonce(null));
    refused("govbr.R2", "scope", login().scope(""));
    refused("govbr.R2", "scope", login().scope("email openid2"));
    refused("govbr.R3", "codeVerifier", login().codeVerifier(null));
    refused("govbr.R3", "codeVerifier", login().codeVerifier("a".repeat(42)));
    refused("govbr.R3", "codeVerifier", login().codeVerifier("a".repeat(129)));
    refused("govbr.R3", "codeVerifier", login().codeVerifier("a".repeat(43) + "+"));
  }

  @Test
  void noRequestIsRefusedAndNoOptionsAreTheDefaults() throws Exception {
    String want = "INVALID_ARGUMENT C-OPT-2 request";
    assertEquals(want, failure(() -> Govbr.authorizationUrl(null)));
    assertEquals(want, failure(() -> Govbr.exchangeCode(null)));
    try (GovbrServer server = new GovbrServer()) {
      assertEquals(server.issuer(), Govbr.exchangeCode(server.request().build(), null).issuer());
    }
  }

  @Test
  void requestsPrintNoSecret() throws Exception { // govbr.R8
    try (GovbrServer server = new GovbrServer()) {
      ExchangeRequest exchange = server.request().build();
      List<Object> printed = List.of(login(), login().build(), server.request(), exchange);
      String shown = printed.toString();
      assertTrue(shown.contains("clientId=" + GovbrServer.CLIENT), shown);
      for (String secret : SECRETS) {
        assertFalse(shown.contains(secret), shown);
      }
    }
  }

  @Test
  void theCodeIsSentOnce() throws Exception {
    try (GovbrServer server = new GovbrServer()) {
      String bare = server.issuer().substring(0, server.issuer().length() - 1);
      assertEquals(
          server.issuer(), Govbr.exchangeCode(server.request().issuer(bare).build()).issuer());
      assertEquals(
          List.of("POST /token", "GET /jwk"),
          server.requests.stream().map(GovbrServer.Seen::line).toList());
      GovbrServer.Seen post = server.requests.get(0);
      byte[] pair = (GovbrServer.CLIENT + ":invented-secret").getBytes(StandardCharsets.UTF_8);
      assertEquals("Basic " + Base64.getEncoder().encodeToString(pair), post.authorization());
      assertEquals("application/x-www-form-urlencoded", post.contentType());
      assertEquals(
          Map.of(
              "grant_type", "authorization_code",
              "code", "invented-code",
              "redirect_uri", "https://app.example/back",
              "code_verifier", GovbrServer.VERIFIER),
          fields(post.body()));
      assertNull(server.requests.get(1).authorization());
    }
  }

  @Test
  void badCallsSendNoRequest() throws Exception {
    try (GovbrServer server = new GovbrServer()) {
      Map<String, ExchangeRequest.Builder> calls = new HashMap<>();
      calls.put("INVALID_INPUT govbr.R4 state", server.request().state("state-2"));
      calls.put("INVALID_ARGUMENT govbr.R4 clientId", server.request().clientId(""));
      calls.put("INVALID_ARGUMENT govbr.R4 clientSecret", server.request().clientSecret(""));
      calls.put("INVALID_ARGUMENT govbr.R4 redirectUri", server.request().redirectUri(""));
      calls.put("INVALID_ARGUMENT govbr.R4 code", server.request().code("\t"));
      calls.put("INVALID_ARGUMENT govbr.R4 state", server.request().state(""));
      calls.put("INVALID_ARGUMENT govbr.R4 expectedState", server.request().expectedState(""));
      calls.put("INVALID_ARGUMENT govbr.R4 expectedNonce", server.request().expectedNonce(null));
      calls.put("INVALID_ARGUMENT govbr.R3 codeVerifier", server.request().codeVerifier(""));
      calls.forEach(
          (want, request) ->
              assertEquals(want, failure(() -> Govbr.exchangeCode(request.build()))));
      ExchangeRequest good = server.request().build();
      ClientOptions noTime = ClientOptions.builder().timeout(Duration.ZERO).build();
      assertEquals(
          "INVALID_ARGUMENT C-NET-2 timeout", failure(() -> Govbr.exchangeCode(good, noTime)));
      ClientOptions elsewhere = ClientOptions.builder().baseUrl("https://evil.example").build();
      assertEquals(
          "INVALID_ARGUMENT govbr.R1 baseUrl", failure(() -> Govbr.exchangeCode(good, elsewhere)));
      assertEquals(List.of(), server.requests);
    }
  }

  private static String exchangeFailure(GovbrServer server) {
    return failure(() -> Govbr.exchangeCode(server.request().build()));
  }

  @ParameterizedTest
  @CsvSource({
    "400, INVALID_INPUT govbr.R5 code",
    "401, AUTH govbr.R5 -",
    "403, AUTH govbr.R5 -",
    "201, UPSTREAM govbr.R5 -",
    "307, UPSTREAM govbr.R5 -",
    "404, UPSTREAM govbr.R5 -",
    "429, RATE_LIMITED C-ERR-2 -",
    "503, UPSTREAM govbr.R5 -"
  })
  void statusesOfTheTokenAddressHaveNoRetryAndNoRedirect(int status, String want) throws Exception {
    try (GovbrServer server = new GovbrServer()) {
      server.token.set(
          new GovbrServer.Canned(status, Objects.requireNonNull(server.token.get()).body()));
      assertEquals(want, exchangeFailure(server));
      assertEquals(1, server.requests.size());
    }
  }

  @ParameterizedTest
  @ValueSource(
      strings = {
        "",
        "null",
        "[]",
        "{}",
        "{\"id_token\":1}",
        "{\"id_token\":\"x\",\"y\":\"\\ud800\"}"
      })
  void tokenRepliesOfTheWrongShapeAreRefused(String body) throws Exception {
    try (GovbrServer server = new GovbrServer()) {
      server.token.set(new GovbrServer.Canned(200, body));
      assertEquals("UPSTREAM govbr.R5 -", exchangeFailure(server));
    }
  }

  @Test
  void repliesAreAtMostOneMebibyte() throws Exception {
    try (GovbrServer server = new GovbrServer()) {
      String body = Objects.requireNonNull(server.token.get()).body();
      String full = body + " ".repeat(1024 * 1024 - body.length());
      server.token.set(new GovbrServer.Canned(200, full));
      assertEquals(GovbrServer.PERSON, Govbr.exchangeCode(server.request().build()).sub());
      server.token.set(new GovbrServer.Canned(200, full + " "));
      assertEquals("UPSTREAM C-ERR-2 -", exchangeFailure(server));
      server.token.set(new GovbrServer.Canned(200, body));
      server.jwk.set(new GovbrServer.Canned(200, full + " "));
      assertEquals("UPSTREAM C-ERR-2 -", exchangeFailure(server));
      server.jwk.set(new GovbrServer.Canned(500, ""));
      assertEquals("UPSTREAM govbr.R5 -", exchangeFailure(server));
    }
  }

  @Test
  void noReplyIsNetworkOrTimeout() throws Exception {
    try (GovbrServer server = new GovbrServer()) {
      ExchangeRequest.Builder request = server.request().issuer("http://127.0.0.1:1/");
      assertEquals("NETWORK C-ERR-2 -", failure(() -> Govbr.exchangeCode(request.build())));
      // The JDK quotes this status line in its own error.
      try (LocalServer broken = new LocalServer(LocalServer.reply("invented-code eyJ\r\n\r\n"))) {
        request.issuer(broken.url());
        assertEquals("NETWORK C-ERR-2 -", failure(() -> Govbr.exchangeCode(request.build())));
      }
      try (LocalServer slow = new LocalServer(LocalServer.after(2000, out -> {}))) {
        request.issuer(slow.url());
        ClientOptions options = ClientOptions.builder().timeout(Duration.ofMillis(100)).build();
        assertEquals(
            "TIMEOUT C-ERR-2 -", failure(() -> Govbr.exchangeCode(request.build(), options)));
      }
    }
  }
}
