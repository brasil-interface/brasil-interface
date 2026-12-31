package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** The input of {@link Govbr#authorizationUrl}. */
public final class AuthorizationRequest {
  final @Nullable String clientId;
  final @Nullable String redirectUri;
  final @Nullable String state;
  final @Nullable String nonce;
  final @Nullable String codeVerifier;
  final String scope;
  final String issuer;

  private AuthorizationRequest(Builder builder) {
    this.clientId = builder.clientId;
    this.redirectUri = builder.redirectUri;
    this.state = builder.state;
    this.nonce = builder.nonce;
    this.codeVerifier = builder.codeVerifier;
    this.scope = builder.scope;
    this.issuer = builder.issuer;
  }

  /** Shows only the client id, the redirect address and the issuer (govbr.R8). */
  @Override
  public String toString() {
    return "AuthorizationRequest[clientId="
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

  /** Builds an {@link AuthorizationRequest}. */
  public static final class Builder {
    private @Nullable String clientId;
    private @Nullable String redirectUri;
    private @Nullable String state;
    private @Nullable String nonce;
    private @Nullable String codeVerifier;
    private String scope = Govbr.DEFAULT_SCOPE;
    private String issuer = Govbr.PRODUCTION_ISSUER;

    private Builder() {}

    /** The client id of the credential. */
    public Builder clientId(@Nullable String value) {
      this.clientId = value;
      return this;
    }

    /** The address gov.br sends the user back to. */
    public Builder redirectUri(@Nullable String value) {
      this.redirectUri = value;
      return this;
    }

    /** New and random for each login. Keep it in the user's session. */
    public Builder state(@Nullable String value) {
      this.state = value;
      return this;
    }

    /** New and random for each login. Keep it in the user's session. */
    public Builder nonce(@Nullable String value) {
      this.nonce = value;
      return this;
    }

    /**
     * New and random for each login, 43 to 128 characters (govbr.R3). Keep it in the user's
     * session.
     */
    public Builder codeVerifier(@Nullable String value) {
      this.codeVerifier = value;
      return this;
    }

    /** Default {@link Govbr#DEFAULT_SCOPE}. Must include {@code openid}. */
    public Builder scope(@Nullable String value) {
      this.scope = value == null ? Govbr.DEFAULT_SCOPE : value;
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
    public AuthorizationRequest build() {
      return new AuthorizationRequest(this);
    }
  }
}
