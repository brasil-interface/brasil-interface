package br.com.brasilinterface.apis;

import com.nimbusds.jose.util.JSONObjectUtils;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.math.BigInteger;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.security.interfaces.RSAPublicKey;
import java.time.Instant;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicReference;
import org.jspecify.annotations.Nullable;

/**
 * A gov.br on this computer, and the tokens it sends. Every person, client, code and key here is
 * invented, and the keys are new in each run.
 */
final class GovbrServer implements AutoCloseable {
  static final String CLIENT = "test-client.example";
  static final String VERIFIER = "invented-verifier-0123456789-0123456789-abcdef";
  static final String PERSON = "00000000191";

  /** A member with this value is taken out. A null value is a JSON null. */
  static final Object REMOVED = new Object();

  static final KeyPair KEY = newKey(2048);
  static final KeyPair OTHER = newKey(2048);

  /** One canned reply. */
  record Canned(int status, String body) {}

  /** One request that came. */
  record Seen(
      String line, @Nullable String authorization, @Nullable String contentType, String body) {}

  private final HttpServer server;
  final List<Seen> requests = new CopyOnWriteArrayList<>();
  final AtomicReference<Canned> token = new AtomicReference<>(new Canned(200, ""));
  final AtomicReference<Canned> jwk = new AtomicReference<>(new Canned(200, ""));

  GovbrServer() throws IOException {
    server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    server.createContext("/", this::answer);
    server.start();
    serveKeys(List.of(jwkOf(KEY, members("use", "sig", "alg", "RS256"))));
    serve(signed(KEY, Map.of(), claims(Map.of())));
  }

  String issuer() {
    return "http://127.0.0.1:" + server.getAddress().getPort() + "/";
  }

  private void answer(HttpExchange exchange) throws IOException {
    try (exchange) {
      String body = new String(exchange.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
      requests.add(
          new Seen(
              exchange.getRequestMethod() + " " + exchange.getRequestURI(),
              exchange.getRequestHeaders().getFirst("Authorization"),
              exchange.getRequestHeaders().getFirst("Content-Type"),
              body));
      Canned reply =
          Objects.requireNonNull(
              "/jwk".equals(exchange.getRequestURI().getPath()) ? jwk.get() : token.get());
      byte[] bytes = reply.body().getBytes(StandardCharsets.UTF_8);
      exchange.getResponseHeaders().set("Location", issuer() + "elsewhere");
      exchange.sendResponseHeaders(reply.status(), bytes.length == 0 ? -1 : bytes.length);
      exchange.getResponseBody().write(bytes);
    }
  }

  void serve(@Nullable Object idToken) {
    token.set(new Canned(200, json(members("access_token", "invented", "id_token", idToken))));
  }

  void serveKeys(List<Map<String, Object>> keys) {
    jwk.set(new Canned(200, json(members("keys", keys))));
  }

  ExchangeRequest.Builder request() {
    return ExchangeRequest.builder()
        .clientId(CLIENT)
        .clientSecret("invented-secret")
        .redirectUri("https://app.example/back")
        .code("invented-code")
        .state("state-1")
        .expectedState("state-1")
        .expectedNonce("nonce-1")
        .codeVerifier(VERIFIER)
        .issuer(issuer());
  }

  Map<String, Object> claims(Map<String, Object> change) {
    return with(
        members(
            "iss", issuer(), "aud", CLIENT, "sub", PERSON, "nonce", "nonce-1", "exp", now() + 60),
        change);
  }

  static long now() {
    return Instant.now().getEpochSecond();
  }

  /** Names and values in turn. */
  static Map<String, Object> members(@Nullable Object... pairs) {
    Map<String, Object> out = new HashMap<>();
    for (int i = 0; i < pairs.length; i += 2) {
      out.put(String.valueOf(pairs[i]), pairs[i + 1]);
    }
    return out;
  }

  private static Map<String, Object> with(Map<String, Object> base, Map<String, Object> change) {
    Map<String, Object> out = new HashMap<>(base);
    out.putAll(change);
    out.values().removeIf(value -> value == REMOVED);
    return out;
  }

  static KeyPair newKey(int bits) {
    try {
      KeyPairGenerator generator = KeyPairGenerator.getInstance("RSA");
      generator.initialize(bits);
      return generator.generateKeyPair();
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  static Map<String, Object> jwkOf(KeyPair key, Map<String, Object> change) {
    RSAPublicKey rsa = (RSAPublicKey) key.getPublic();
    return with(
        members(
            "kty",
            "RSA",
            "kid",
            "rsa1",
            "n",
            b64(unsigned(rsa.getModulus())),
            "e",
            b64(unsigned(rsa.getPublicExponent()))),
        change);
  }

  /** The bytes of a number, with no sign byte. */
  static byte[] unsigned(BigInteger number) {
    byte[] bytes = number.toByteArray();
    return bytes[0] == 0 ? Arrays.copyOfRange(bytes, 1, bytes.length) : bytes;
  }

  static String b64(byte[] bytes) {
    return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
  }

  static String json(Map<String, Object> value) {
    return JSONObjectUtils.toJSONString(value);
  }

  static String part(Map<String, Object> value) {
    return b64(json(value).getBytes(StandardCharsets.UTF_8));
  }

  /** The part of a token that is signed. */
  static String input(Map<String, Object> header, Map<String, Object> claims) {
    return part(with(members("alg", "RS256", "kid", "rsa1"), header)) + "." + part(claims);
  }

  static String signed(KeyPair key, Map<String, Object> header, Map<String, Object> claims) {
    String text = input(header, claims);
    String hash = "RS512".equals(header.get("alg")) ? "SHA512" : "SHA256";
    try {
      Signature signer = Signature.getInstance(hash + "withRSA");
      signer.initSign(key.getPrivate());
      signer.update(text.getBytes(StandardCharsets.UTF_8));
      return text + "." + b64(signer.sign());
    } catch (GeneralSecurityException e) {
      throw new IllegalStateException(e);
    }
  }

  @Override
  public void close() {
    server.stop(0);
  }
}
