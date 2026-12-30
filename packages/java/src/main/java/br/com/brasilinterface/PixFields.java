package br.com.brasilinterface;

import java.math.BigDecimal;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * The checks the Pix request bodies share: the text fields of a request, read in the order the
 * caller asks, the amounts, the JSON quoting and the CPF or CNPJ of the payer. Internal: the Pix
 * classes extend it or use it.
 */
class PixFields {
  private static final Pattern MONEY = Pattern.compile("(0|[1-9][0-9]{0,9})(\\.[0-9]{1,2})?");
  // UTF-8 cannot carry half of a surrogate pair, so it is not text (DEC-414).
  private static final Pattern LONE_SURROGATE = Pattern.compile("\\p{Cs}");
  private static final Pattern CONTROL = Pattern.compile("\\p{Cc}"); // pixCharge.R2

  private final String fn;
  private final String shape;
  private final @Nullable String control;

  /**
   * {@code shape} is the rule of a field that is missing or not text. {@code control} is the rule
   * of a control character, when it is not the rule of the field itself.
   */
  PixFields(String fn, String shape, @Nullable String control) {
    this.fn = fn;
    this.shape = shape;
    this.control = control;
  }

  /** The error for a field that breaks {@code rule}. */
  BrasilInterfaceException bad(String field, String rule) {
    return BrasilInterfaceException.badArgument(fn, field, rule, fn + ": bad " + field);
  }

  /** The error for a record that is null. */
  BrasilInterfaceException notRecord() {
    return bad("fields", shape);
  }

  /** A required text field. Null is refused by the rule of the shape. */
  String required(String field, @Nullable String value) {
    if (value == null) {
      throw bad(field, shape);
    }
    return value;
  }

  /** An amount above zero, in hundredths (pixCharge.R5). */
  long positive(String field, String rule, String value) {
    if (!MONEY.matcher(value).matches()) {
      throw bad(field, rule);
    }
    long cents = new BigDecimal(value).movePointRight(2).longValueExact();
    if (cents == 0) {
      throw bad(field, rule);
    }
    return cents;
  }

  /**
   * A text of 1 to {@code max} code points, quoted. A control character breaks the control rule.
   */
  String text(String field, String rule, int max, String value) {
    if (LONE_SURROGATE.matcher(value).find()) {
      throw bad(field, shape);
    }
    int length = value.codePointCount(0, value.length());
    if (length < 1 || length > max) {
      throw bad(field, rule);
    }
    if (CONTROL.matcher(value).find()) {
      throw bad(field, control == null ? rule : control);
    }
    return quote(value);
  }

  /** The member {@code "json":"text",} when the field is there, or empty when it is not. */
  String member(String json, String field, String rule, int max, Optional<String> given) {
    return given.map(text -> "\"" + json + "\":" + text(field, rule, max, text) + ",").orElse("");
  }

  /** The {@code cpf} or {@code cnpj} member of the payer, without the mask. */
  String document(String id, String rule) {
    if (Cpf.isValid(id)) {
      return "\"cpf\":\"" + Cpf.parse(id) + "\"";
    }
    if (Cnpj.isValid(id)) {
      return "\"cnpj\":\"" + Cnpj.parse(id) + "\"";
    }
    throw bad("payerTaxId", rule);
  }

  /** The text, when it is one of the codes. */
  String choice(String field, String rule, List<String> codes, String text) {
    if (!codes.contains(text)) {
      throw bad(field, rule);
    }
    return text;
  }

  /** Text as a JSON string. Only the quote and the backslash need a backslash (pixCharge.R3). */
  static String quote(String text) {
    return "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
  }

  /** Hundredths as a JSON string with two places, such as {@code "37.00"}. */
  static String money(long cents) {
    return "\"" + String.format(Locale.ROOT, "%d.%02d", cents / 100, cents % 100) + "\"";
  }
}
