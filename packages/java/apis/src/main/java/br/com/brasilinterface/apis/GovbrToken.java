package br.com.brasilinterface.apis;

import com.nimbusds.jose.JOSEException;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.crypto.RSASSAVerifier;
import com.nimbusds.jose.jwk.JWK;
import com.nimbusds.jose.jwk.JWKMatcher;
import com.nimbusds.jose.jwk.KeyType;
import com.nimbusds.jose.jwk.KeyUse;
import com.nimbusds.jose.proc.BadJOSEException;
import com.nimbusds.jose.util.JSONObjectUtils;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import com.nimbusds.jwt.proc.DefaultJWTClaimsVerifier;
import java.security.interfaces.RSAPublicKey;
import java.text.ParseException;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Stream;
import org.jspecify.annotations.Nullable;

/** The checks of an ID token (govbr.R6) and what it says (govbr.R7). */
final class GovbrToken {
  private static final int MIN_KEY_BITS = 2048;

  private GovbrToken() {}

  /** What the claims of a token must match. */
  record Expected(String issuer, String clientId, String nonce) {}

  /**
   * The session of a token that passes every check, or empty. The errors of the library may carry
   * the claims, so none goes on (govbr.R8).
   */
  static Optional<Govbr.Session> sessionOf(String token, String keySet, Expected expected) {
    try {
      SignedJWT jwt = SignedJWT.parse(token);
      Optional<RSAPublicKey> key = keyOf(jwt, keySet);
      if (key.isEmpty() || !jwt.verify(new RSASSAVerifier(key.get()))) {
        return Optional.empty();
      }
      // The claims as sent: JWTClaimsSet turns a sub that is a number into text.
      Map<String, Object> claims = jwt.getPayload().toJSONObject();
      JWTClaimsSet set = jwt.getJWTClaimsSet();
      claimsVerifier(expected).verify(set, null);
      if (!(claims.get("sub") instanceof String sub)
          || Text.trimmed(sub).isEmpty()
          || !expected.clientId().equals(claims.getOrDefault("azp", expected.clientId()))
          || (claims.containsKey("nbf") && !reached(claims.get("nbf")))) {
        return Optional.empty();
      }
      return Optional.of(
          new Govbr.Session(
              sub,
              expected.issuer(),
              set.getExpirationTime().toInstant().getEpochSecond(),
              text(claims.get("name")),
              text(claims.get("email")),
              verified(claims.get("email_verified")),
              texts(claims.get("amr")),
              claims.get("reliability_info") instanceof Map<?, ?> info
                  ? text(info.get("level"))
                  : Optional.empty()));
    } catch (ParseException | JOSEException | BadJOSEException | RuntimeException e) {
      return Optional.empty();
    }
  }

  /** Whether nbf has come, read as sent: a huge one overflows the Date of the library. */
  private static boolean reached(@Nullable Object time) {
    return time instanceof Number seconds
        && seconds.doubleValue() <= System.currentTimeMillis() / 1000.0;
  }

  /**
   * Checks iss, aud, nonce, exp and nbf. Without the required set, the library takes a token with
   * no exp.
   */
  private static DefaultJWTClaimsVerifier<?> claimsVerifier(Expected expected) {
    DefaultJWTClaimsVerifier<?> verifier =
        new DefaultJWTClaimsVerifier<>(
            expected.clientId(),
            new JWTClaimsSet.Builder()
                .issuer(expected.issuer())
                .claim("nonce", expected.nonce())
                .build(),
            Set.of("exp"));
    verifier.setMaxClockSkew(0);
    return verifier;
  }

  /**
   * The one RSA key for RS256 signatures that the token names, from the key list only. The keys are
   * read one by one, because the library refuses a whole list for one key it cannot read.
   */
  private static Optional<RSAPublicKey> keyOf(SignedJWT jwt, String keySet)
      throws ParseException, JOSEException {
    String kid = jwt.getHeader().getKeyID();
    if (kid == null || !JWSAlgorithm.RS256.equals(jwt.getHeader().getAlgorithm())) {
      return Optional.empty();
    }
    JWKMatcher matcher =
        new JWKMatcher.Builder()
            .keyType(KeyType.RSA)
            .keyID(kid)
            .keyUses(KeyUse.SIGNATURE, null)
            .algorithms(JWSAlgorithm.RS256, null)
            .build();
    List<JWK> found =
        keysOf(JSONObjectUtils.parse(keySet).get("keys")).filter(matcher::matches).toList();
    if (found.size() != 1) {
      return Optional.empty();
    }
    RSAPublicKey rsa = found.get(0).toRSAKey().toRSAPublicKey();
    // The library's own size counts whole bytes, zeros at the start included.
    return rsa.getModulus().bitLength() < MIN_KEY_BITS ? Optional.empty() : Optional.of(rsa);
  }

  /** The keys of the list that the library can read. */
  private static Stream<JWK> keysOf(@Nullable Object list) {
    return list instanceof List<?> items
        ? items.stream().flatMap(item -> parsed(item).stream())
        : Stream.empty();
  }

  private static Optional<JWK> parsed(@Nullable Object item) {
    if (!(item instanceof Map<?, ?> members)) {
      return Optional.empty();
    }
    Map<String, Object> key = new HashMap<>();
    members.forEach((name, value) -> key.put(String.valueOf(name), value));
    try {
      return Optional.of(JWK.parse(key));
    } catch (ParseException | RuntimeException e) {
      return Optional.empty();
    }
  }

  private static Optional<String> text(@Nullable Object claim) {
    return claim instanceof String value ? Optional.of(value) : Optional.empty();
  }

  /** The guide shows the text "true" where OpenID Connect has a boolean (govbr.R7). */
  private static Optional<Boolean> verified(@Nullable Object claim) {
    return switch (String.valueOf(claim)) {
      case "true" -> Optional.of(true);
      case "false" -> Optional.of(false);
      default -> Optional.empty();
    };
  }

  /** A list of texts, or empty for anything else. */
  private static Optional<List<String>> texts(@Nullable Object claim) {
    if (claim instanceof List<?> list && list.stream().allMatch(String.class::isInstance)) {
      return Optional.of(list.stream().map(String.class::cast).toList());
    }
    return Optional.empty();
  }
}
