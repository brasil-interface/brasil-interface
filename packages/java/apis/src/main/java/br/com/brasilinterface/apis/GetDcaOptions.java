package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** Options for {@link Siconfi#getDca(long, long, GetDcaOptions)}. */
public final class GetDcaOptions {
  private final @Nullable String annex;
  private final ClientOptions client;

  private GetDcaOptions(Builder builder) {
    this.annex = builder.annex;
    this.client = builder.client;
  }

  @Nullable String annex() {
    return annex;
  }

  ClientOptions clientOptions() {
    return client;
  }

  /** A builder with every option at its default. */
  public static Builder builder() {
    return new Builder();
  }

  /** Builds a {@link GetDcaOptions}. */
  public static final class Builder {
    private @Nullable String annex;
    private ClientOptions client = ClientOptions.builder().build();

    private Builder() {}

    /** Sets the optional annex filter ({@code no_anexo}). */
    public Builder annex(@Nullable String value) {
      this.annex = value;
      return this;
    }

    /** Sets the client options. */
    public Builder clientOptions(ClientOptions value) {
      this.client = value;
      return this;
    }

    /** Builds the options. */
    public GetDcaOptions build() {
      return new GetDcaOptions(this);
    }
  }
}
