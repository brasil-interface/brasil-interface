package br.com.brasilinterface.apis;

import org.jspecify.annotations.Nullable;

/** Options for {@link Siconfi#getRgf(long, long, long, String, GetRgfOptions)}. */
public final class GetRgfOptions {
  private final Periodicity periodicity;
  private final StatementType statementType;
  private final @Nullable String annex;
  private final ClientOptions client;

  private GetRgfOptions(Builder builder) {
    this.periodicity = builder.periodicity;
    this.statementType = builder.statementType;
    this.annex = builder.annex;
    this.client = builder.client;
  }

  Periodicity periodicity() {
    return periodicity;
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

  /** Builds a {@link GetRgfOptions}. */
  public static final class Builder {
    private Periodicity periodicity = Periodicity.QUADRIMESTRAL;
    private StatementType statementType = StatementType.STANDARD;
    private @Nullable String annex;
    private ClientOptions client = ClientOptions.builder().build();

    private Builder() {}

    /** Sets the periodicity ({@code QUADRIMESTRAL} or {@code SEMESTRAL}). */
    public Builder periodicity(Periodicity value) {
      this.periodicity = value;
      return this;
    }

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
    public GetRgfOptions build() {
      return new GetRgfOptions(this);
    }
  }
}
