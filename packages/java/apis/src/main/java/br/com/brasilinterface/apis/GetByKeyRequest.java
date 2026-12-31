package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** The input of {@link ReceivedInvoice#getByKey}. */
public final class GetByKeyRequest extends ReceivedInvoiceRequest {
  final @Nullable String key;

  private GetByKeyRequest(Builder builder) {
    super(builder);
    this.key = builder.key;
  }

  /** A builder with no required value set. */
  public static Builder builder() {
    return new Builder();
  }

  /** Builds a {@link GetByKeyRequest}. */
  public static final class Builder extends ReceivedInvoiceRequest.Builder<Builder> {
    private @Nullable String key;

    private Builder() {}

    @Override
    Builder self() {
      return this;
    }

    /** An NF-e key, of model 55. */
    public Builder key(@Nullable String value) {
      this.key = value;
      return this;
    }

    /** Builds the request. {@link ReceivedInvoice} checks its values. */
    public GetByKeyRequest build() {
      return new GetByKeyRequest(this);
    }
  }
}
