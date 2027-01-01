package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** What every function of {@link ReceivedInvoice} needs. {@link ReceivedInvoice} checks it. */
public abstract sealed class ReceivedInvoiceRequest
    permits ListSinceRequest, GetByNsuRequest, GetByKeyRequest {
  final @Nullable String certificatePem;
  final @Nullable String privateKeyPem;
  final @Nullable String taxId;
  final ReceivedInvoice.Environment environment;
  final @Nullable String stateCode;

  ReceivedInvoiceRequest(Builder<?> builder) {
    this.certificatePem = builder.certificatePem;
    this.privateKeyPem = builder.privateKeyPem;
    this.taxId = builder.taxId;
    this.environment = builder.environment;
    this.stateCode = builder.stateCode;
  }

  /** Shows only the environment and the state (receivedInvoice.R10). */
  @Override
  public final String toString() {
    return getClass().getSimpleName()
        + "[environment="
        + environment
        + ", stateCode="
        + stateCode
        + "]";
  }

  /**
   * Sets what every request has.
   *
   * @param <B> the builder itself
   */
  public abstract static sealed class Builder<B extends Builder<B>>
      permits ListSinceRequest.Builder, GetByNsuRequest.Builder, GetByKeyRequest.Builder {
    private @Nullable String certificatePem;
    private @Nullable String privateKeyPem;
    private @Nullable String taxId;
    private ReceivedInvoice.Environment environment = ReceivedInvoice.Environment.PRODUCTION;
    private @Nullable String stateCode;

    Builder() {
      // Only the requests of this package have one.
    }

    abstract B self();

    /** The certificate of the company or person in PEM, then any others of its chain. */
    public B certificatePem(@Nullable String value) {
      this.certificatePem = value;
      return self();
    }

    /**
     * The key of the certificate: PKCS 8 in PEM ({@code BEGIN PRIVATE KEY}), not encrypted. Keep it
     * as you keep a password. To turn another kind of key into this one: {@code openssl pkcs8
     * -topk8 -nocrypt -in key.pem -out key8.pem}.
     */
    public B privateKeyPem(@Nullable String value) {
      this.privateKeyPem = value;
      return self();
    }

    /** The CNPJ, letters included, or the CPF to read for, with or without its mask. */
    public B taxId(@Nullable String value) {
      this.taxId = value;
      return self();
    }

    /** The service to ask. Default: production. */
    public B environment(ReceivedInvoice.@Nullable Environment value) {
      this.environment = value == null ? ReceivedInvoice.Environment.PRODUCTION : value;
      return self();
    }

    /** The IBGE code of a state, for example {@code 35}. Default: none. */
    public B stateCode(@Nullable String value) {
      this.stateCode = value;
      return self();
    }
  }
}
