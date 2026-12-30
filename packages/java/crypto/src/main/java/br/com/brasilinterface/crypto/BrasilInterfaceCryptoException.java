package br.com.brasilinterface.crypto;

public final class BrasilInterfaceCryptoException extends RuntimeException {
  public enum ErrorKind { INVALID_INPUT, INVALID_ARGUMENT }

  private final ErrorKind kind;
  private final String function;
  private final String rule;
  private final String field;

  public BrasilInterfaceCryptoException(ErrorKind kind, String function, String message, String rule, String field) {
    super(message);
    this.kind = kind;
    this.function = function;
    this.rule = rule;
    this.field = field;
  }

  public ErrorKind getKind() { return kind; }
  public String getFunction() { return function; }
  public String getRule() { return rule; }
  public String getField() { return field; }
}
