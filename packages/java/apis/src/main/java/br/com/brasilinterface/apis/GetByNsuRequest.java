package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** The input of {@link ReceivedInvoice#getByNsu}. */
public final class GetByNsuRequest extends ReceivedInvoiceRequest {
  final @Nullable String nsu;

  private GetByNsuRequest(Builder builder) {
    super(builder);
    this.nsu = builder.nsu;
  }

  /** A builder with no required value set. */
  public static Builder builder() {
    return new Builder();
  }

  /** Builds a {@link GetByNsuRequest}. */
  public static final class Builder extends ReceivedInvoiceRequest.Builder<Builder> {
    private @Nullable String nsu;

    private Builder() {}

    @Override
    Builder self() {
      return this;
    }

    /** The NSU, 1 to 15 digits. */
    public Builder nsu(@Nullable String value) {
      this.nsu = value;
      return this;
    }

    /** Builds the request. {@link ReceivedInvoice} checks its values. */
    public GetByNsuRequest build() {
      return new GetByNsuRequest(this);
    }
  }
}
