package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** The input of {@link Govbr#exchangeCode}. */
public final class ExchangeRequest {
  final @Nullable String clientId;
  final @Nullable String clientSecret;
  final @Nullable String redirectUri;
  final @Nullable String code;
  final @Nullable String state;
  final @Nullable String expectedState;
  final @Nullable String expectedNonce;
  final @Nullable String codeVerifier;
  final String issuer;

  private ExchangeRequest(Builder builder) {
    this.clientId = builder.clientId;
    this.clientSecret = builder.clientSecret;
    this.redirectUri = builder.redirectUri;
    this.code = builder.code;
    this.state = builder.state;
    this.expectedState = builder.expectedState;
    this.expectedNonce = builder.expectedNonce;
    this.codeVerifier = builder.codeVerifier;
    this.issuer = builder.issuer;
  }

  /** Shows only the client id, the redirect address and the issuer (govbr.R8). */
  @Override
  public String toString() {
    return "ExchangeRequest[clientId="
        + clientId
        + ", redirectUri="
        + redirectUri
        + ", issuer="
        + issuer
        + "]";
  }

  /** A builder with no required value set. */
  public static Builder builder() {
    return new Builder();
  }

  /** Builds an {@link ExchangeRequest}. */
  public static final class Builder {
    private @Nullable String clientId;
    private @Nullable String clientSecret;
    private @Nullable String redirectUri;
    private @Nullable String code;
    private @Nullable String state;
    private @Nullable String expectedState;
    private @Nullable String expectedNonce;
    private @Nullable String codeVerifier;
    private String issuer = Govbr.PRODUCTION_ISSUER;

    private Builder() {}

    /** The client id of the credential. */
    public Builder clientId(@Nullable String value) {
      this.clientId = value;
      return this;
    }

    /** The client secret of the credential. */
    public Builder clientSecret(@Nullable String value) {
      this.clientSecret = value;
      return this;
    }

    /** The address gov.br sends the user back to. */
    public Builder redirectUri(@Nullable String value) {
      this.redirectUri = value;
      return this;
    }

    /** The {@code code} that came back to {@code redirectUri}. */
    public Builder code(@Nullable String value) {
      this.code = value;
      return this;
    }

    /** The {@code state} that came back to {@code redirectUri}. */
    public Builder state(@Nullable String value) {
      this.state = value;
      return this;
    }

    /** The {@code state} kept in the user's session. */
    public Builder expectedState(@Nullable String value) {
      this.expectedState = value;
      return this;
    }

    /** The {@code nonce} kept in the user's session. */
    public Builder expectedNonce(@Nullable String value) {
      this.expectedNonce = value;
      return this;
    }

    /** The {@code codeVerifier} kept in the user's session. */
    public Builder codeVerifier(@Nullable String value) {
      this.codeVerifier = value;
      return this;
    }

    /**
     * {@link Govbr#PRODUCTION_ISSUER} (the default), {@link Govbr#STAGING_ISSUER}, or {@code
     * http://127.0.0.1:<port>/} for the fake server.
     */
    public Builder issuer(@Nullable String value) {
      this.issuer = value == null ? Govbr.PRODUCTION_ISSUER : value;
      return this;
    }

    /** Builds the request. {@link Govbr} checks its values. */
    public ExchangeRequest build() {
      return new ExchangeRequest(this);
    }
  }
}
