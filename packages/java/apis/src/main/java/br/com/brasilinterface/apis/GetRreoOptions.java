package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** Options for {@link Siconfi#getRreo(long, long, long, GetRreoOptions)}. */
public final class GetRreoOptions {
  private final StatementType statementType;
  private final @Nullable String annex;
  private final ClientOptions client;

  private GetRreoOptions(Builder builder) {
    this.statementType = builder.statementType;
    this.annex = builder.annex;
    this.client = builder.client;
  }

  StatementType statementType() {
    return statementType;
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

  /** Builds a {@link GetRreoOptions}. */
  public static final class Builder {
    private StatementType statementType = StatementType.STANDARD;
    private @Nullable String annex;
    private ClientOptions client = ClientOptions.builder().build();

    private Builder() {}

    /** Sets the statement type ({@code STANDARD} or {@code SIMPLIFIED}). */
    public Builder statementType(StatementType value) {
      this.statementType = value;
      return this;
    }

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
    public GetRreoOptions build() {
      return new GetRreoOptions(this);
    }
  }
}
