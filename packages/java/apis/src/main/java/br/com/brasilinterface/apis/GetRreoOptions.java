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

  public static Builder builder() {
    return new Builder();
  }

  public static final class Builder {
    private StatementType statementType = StatementType.STANDARD;
    private @Nullable String annex;
    private ClientOptions client = ClientOptions.builder().build();

    private Builder() {}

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

    public GetRreoOptions build() {
      return new GetRreoOptions(this);
    }
  }
}
