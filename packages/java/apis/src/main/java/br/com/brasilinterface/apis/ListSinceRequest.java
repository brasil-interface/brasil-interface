package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** The input of {@link ReceivedInvoice#listSince}. */
public final class ListSinceRequest extends ReceivedInvoiceRequest {
  private static final String START = "0";

  final String afterNsu;

  private ListSinceRequest(Builder builder) {
    super(builder);
    this.afterNsu = builder.afterNsu;
  }

  /** A builder with no required value set. */
  public static Builder builder() {
    return new Builder();
  }

  /** Builds a {@link ListSinceRequest}. */
  public static final class Builder extends ReceivedInvoiceRequest.Builder<Builder> {
    private String afterNsu = START;

    private Builder() {}

    @Override
    Builder self() {
      return this;
    }

    /** The {@code lastNsu} of the page before, 1 to 15 digits. Default: {@code 0}. */
    public Builder afterNsu(@Nullable String value) {
      this.afterNsu = value == null ? START : value;
      return this;
    }

    /** Builds the request. {@link ReceivedInvoice} checks its values. */
    public ListSinceRequest build() {
      return new ListSinceRequest(this);
    }
  }
}
