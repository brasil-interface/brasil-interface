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

  public static Builder builder() {
    return new Builder();
  }

  public static final class Builder {
    private Periodicity periodicity = Periodicity.QUADRIMESTRAL;
    private StatementType statementType = StatementType.STANDARD;
    private @Nullable String annex;
    private ClientOptions client = ClientOptions.builder().build();

    private Builder() {}

    public Builder periodicity(Periodicity value) {
      this.periodicity = value;
      return this;
    }

    public Builder statementType(StatementType value) {
      this.statementType = value;
      return this;
    }

    public Builder annex(@Nullable String value) {
      this.annex = value;
      return this;
    }

    public Builder clientOptions(ClientOptions value) {
      this.client = value;
      return this;
    }

    public GetRgfOptions build() {
      return new GetRgfOptions(this);
    }
  }
}
