package br.com.brasilinterface.apis;

import java.time.Duration;
import java.util.Optional;
import org.jspecify.annotations.Nullable;

/** The options of {@link ReceivedInvoice}. The address is a closed list (receivedInvoice.R1). */
public final class ReceivedInvoiceOptions {
  final ClientOptions client;
  final Optional<String> serverCaPem;

  private ReceivedInvoiceOptions(Builder builder) {
    this.client = builder.client.build();
    this.serverCaPem = builder.serverCaPem;
  }

  /** A builder with every option at its default. */
  public static Builder builder() {
    return new Builder();
  }

  /** Builds a {@link ReceivedInvoiceOptions}. */
  public static final class Builder {
    private final ClientOptions.Builder client = ClientOptions.builder();
    private Optional<String> serverCaPem = Optional.empty();

    private Builder() {}

    /**
     * Only for a fake server: {@code https://127.0.0.1:<port>/}. It needs {@link #serverCaPem}.
     * Default: the address of the environment.
     */
    public Builder baseUrl(@Nullable String value) {
      client.baseUrl(value);
      return this;
    }

    /** The only root trusted for the fake server, in PEM. */
    public Builder serverCaPem(@Nullable String value) {
      this.serverCaPem = Optional.ofNullable(value);
      return this;
    }

    /** The time the request may take, body included. Default 10 seconds. */
    public Builder timeout(@Nullable Duration value) {
      client.timeout(value);
      return this;
    }

    /** The {@code User-Agent} header. */
    public Builder userAgent(@Nullable String value) {
      client.userAgent(value);
      return this;
    }

    /** Builds the options. */
    public ReceivedInvoiceOptions build() {
      return new ReceivedInvoiceOptions(this);
    }
  }
}
