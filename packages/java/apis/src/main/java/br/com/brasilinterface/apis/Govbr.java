package br.com.brasilinterface.apis;

import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Arrays;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * The gov.br Login Único, for public bodies only: a production credential needs an official
 * government domain (spec domain {@code govbr}).
 */
public final class Govbr {
  /** The gov.br login. The default. */
  public static final String PRODUCTION_ISSUER = "https://sso.acesso.gov.br/";

  /** The gov.br login for tests. */
  public static final String STAGING_ISSUER = "https://sso.staging.acesso.gov.br/";

  /** The scope of a request that sets none. */
  public static final String DEFAULT_SCOPE =
      "openid email profile govbr_confiabilidades govbr_confiabilidades_idtoken";

  private static final Pattern LOCAL_ISSUER =
      Pattern.compile("http://127\\.0\\.0\\.1:([1-9][0-9]{0,4})/");
  private static final Pattern VERIFIER = Pattern.compile("[A-Za-z0-9\\-._~]{43,128}");

  private Govbr() {}

  /**
   * Who logged in. An optional value that gov.br did not send is empty.
   *
   * @param sub the CPF, as gov.br sent it
   * @param issuer the issuer, with its final slash
   * @param expiresAt when the ID token ends, in seconds since 1970
   * @param name the name
   * @param email the e-mail address
   * @param emailVerified whether gov.br checked the e-mail address
   * @param amr how the user logged in
   * @param level the account level, for example {@code gold}
   */
  public record Session(
      String sub,
      String issuer,
      long expiresAt,
      Optional<String> name,
      Optional<String> email,
      Optional<Boolean> emailVerified,
      Optional<List<String>> amr,
      Optional<String> level) {}

  /** One named text of a request. */
  private record Argument(String field, @Nullable String value) {}

  /** The address of the gov.br login page, with PKCE (govbr.R2, govbr.R3). */
  public static String authorizationUrl(@Nullable AuthorizationRequest given) {
    String fn = "govbr.authorizationUrl";
    AuthorizationRequest request = required(fn, given);
    String root = issuerOf(fn, request.issuer);
    String clientId = text(fn, "govbr.R2", new Argument("clientId", request.clientId));
    String redirectUri = text(fn, "govbr.R2", new Argument("redirectUri", request.redirectUri));
    String state = text(fn, "govbr.R2", new Argument("state", request.state));
    String nonce = text(fn, "govbr.R2", new Argument("nonce", request.nonce));
    if (!Arrays.asList(request.scope.split(" ")).contains("openid")) {
      throw Http.invalidArgument(fn, "scope", "govbr.R2", fn + ": scope must include openid");
    }
    String verifier = verifierOf(fn, request.codeVerifier);
    return root
        + "authorize?"
        + form(
            "response_type",
            "code",
            "client_id",
            clientId,
            "scope",
            request.scope,
            "redirect_uri",
            redirectUri,
            "nonce",
            nonce,
            "state",
            state,
            "code_challenge",
            digestOf("SHA-256", verifier),
            "code_challenge_method",
            "S256");
  }

  /** As {@link #exchangeCode(ExchangeRequest, ClientOptions)}, with the default options. */
  public static Session exchangeCode(@Nullable ExchangeRequest request) {
    return exchangeCode(request, null);
  }

  /**
   * Trades the code for the ID token (govbr.R5), checks the token (govbr.R6) and returns who logged
   * in. The options are the timeout and the user agent. A {@code baseUrl} is {@code
   * INVALID_ARGUMENT}: only the issuer says where the client secret goes.
   */
  public static Session exchangeCode(
      @Nullable ExchangeRequest given, @Nullable ClientOptions options) {
    String fn = "govbr.exchangeCode";
    ExchangeRequest request = required(fn, given);
    String root = issuerOf(fn, request.issuer);
    String clientId = text(fn, "govbr.R4", new Argument("clientId", request.clientId));
    String secret = text(fn, "govbr.R4", new Argument("clientSecret", request.clientSecret));
    String redirectUri = text(fn, "govbr.R4", new Argument("redirectUri", request.redirectUri));
    String code = text(fn, "govbr.R4", new Argument("code", request.code));
    String state = text(fn, "govbr.R4", new Argument("state", request.state));
    String expected = text(fn, "govbr.R4", new Argument("expectedState", request.expectedState));
    final String nonce = text(fn, "govbr.R4", new Argument("expectedNonce", request.expectedNonce));
    String verifier = verifierOf(fn, request.codeVerifier);
    if (options != null && options.baseUrl().isPresent()) {
      throw Http.invalidArgument(
          fn, "baseUrl", "govbr.R1", fn + ": set the issuer instead of baseUrl");
    }
    Http.Client client = Http.clientOf(fn, root, options);
    if (!state.equals(expected)) {
      throw Http.invalidInput(
          fn, "state", "govbr.R4", fn + ": state is not the one of this session");
    }
    String basic =
        Base64.getEncoder()
            .encodeToString((clientId + ":" + secret).getBytes(StandardCharsets.UTF_8));
    String form =
        form(
            "grant_type", "authorization_code",
            "code", code,
            "redirect_uri", redirectUri,
            "code_verifier", verifier);
    String token =
        tokenOf(
            fn,
            Http.request(
                CheckedClient.SHARED,
                client,
                new Http.Send(
                    "/token",
                    new Http.Form(
                        form,
                        Map.of(
                            "content-type",
                            "application/x-www-form-urlencoded",
                            "authorization",
                            "Basic " + basic),
                        true),
                    Http.MEBIBYTE)));
    Http.Reply keys =
        Http.request(CheckedClient.SHARED, client, new Http.Send("/jwk", null, Http.MEBIBYTE));
    objectOf(fn, keys);
    return GovbrToken.sessionOf(token, keys.text(), new GovbrToken.Expected(root, clientId, nonce))
        .orElseThrow(() -> upstream(fn, "govbr.R6", "the id_token did not pass the checks"));
  }

  /** The {@code id_token} of the reply to the code (govbr.R5). */
  private static String tokenOf(String fn, Http.Reply reply) {
    if (reply.status() == 400) {
      throw Http.invalidInput(fn, "code", "govbr.R5", fn + ": gov.br refused the code");
    }
    if (reply.status() == 401 || reply.status() == 403) {
      throw Http.error(ApiErrorKind.AUTH, fn, "govbr.R5", "HTTP " + reply.status());
    }
    if (objectOf(fn, reply).get("id_token") instanceof String token) {
      return token;
    }
    throw upstream(fn, "govbr.R5", "the reply has no id_token");
  }

  /** The JSON object of a 200 reply, else {@code upstream} (govbr.R5). */
  private static Map<?, ?> objectOf(String fn, Http.Reply reply) {
    if (reply.status() != 200) {
      throw upstream(fn, "govbr.R5", "HTTP " + reply.status());
    }
    if (Json.parseOrNone(reply.text()) instanceof Map<?, ?> body) {
      return body;
    }
    throw upstream(fn, "govbr.R5", "the reply is not a JSON object");
  }

  private static BrasilInterfaceApiException upstream(String fn, String rule, String detail) {
    return Http.error(ApiErrorKind.UPSTREAM, fn, rule, detail);
  }

  /** The issuer with its final slash (govbr.R1). */
  private static String issuerOf(String fn, String given) {
    String issuer = given.endsWith("/") ? given : given + "/";
    Matcher local = LOCAL_ISSUER.matcher(issuer);
    if (PRODUCTION_ISSUER.equals(issuer)
        || STAGING_ISSUER.equals(issuer)
        || (local.matches() && Integer.parseInt(local.group(1)) <= 65_535)) {
      return issuer;
    }
    throw Http.invalidArgument(
        fn,
        "issuer",
        "govbr.R1",
        fn + ": issuer must be a gov.br issuer or http://127.0.0.1:<port>/");
  }

  private static <T> T required(String fn, @Nullable T request) {
    if (request == null) {
      throw Http.invalidArgument(fn, "request", "C-OPT-2", fn + ": the request is null");
    }
    return request;
  }

  private static String text(String fn, String rule, Argument argument) {
    String value = argument.value();
    if (value == null || Text.trimmed(value).isEmpty()) {
      throw Http.invalidArgument(
          fn, argument.field(), rule, fn + ": " + argument.field() + " must not be blank");
    }
    return value;
  }

  private static String verifierOf(String fn, @Nullable String value) {
    if (value == null || !VERIFIER.matcher(value).matches()) {
      throw Http.invalidArgument(
          fn,
          "codeVerifier",
          "govbr.R3",
          fn + ": codeVerifier must be 43 to 128 of A-Z a-z 0-9 - . _ ~");
    }
    return value;
  }

  /** Names and values in turn, form-encoded. */
  private static String form(String... pairs) {
    StringBuilder out = new StringBuilder();
    for (int i = 0; i < pairs.length; i += 2) {
      out.append(i == 0 ? "" : "&")
          .append(pairs[i])
          .append('=')
          .append(URLEncoder.encode(pairs[i + 1], StandardCharsets.UTF_8));
    }
    return out.toString();
  }

  /** The digest of a text, base64url without padding (govbr.R3). */
  static String digestOf(String algorithm, String text) {
    try {
      byte[] digest =
          MessageDigest.getInstance(algorithm).digest(text.getBytes(StandardCharsets.UTF_8));
      return Base64.getUrlEncoder().withoutPadding().encodeToString(digest);
    } catch (NoSuchAlgorithmException e) {
      throw new IllegalStateException(e);
    }
  }
}
