package br.com.brasilinterface;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * Reads the JSON body of a Pix API notification. A body that is not an object, or a field of the
 * wrong shape, is {@code INVALID_INPUT} with the rule that fails. Internal.
 */
final class PixBody {
  private static final Pattern AMOUNT = Pattern.compile("[0-9]{1,10}\\.[0-9]{2}");
  private static final int MAX_CODE_POINTS = 1_000_000; // the cap of the body (documentScan.R1)

  private final String fn;
  private final String rule;

  /** {@code rule} is the general rule of the function, for every shape that no list rule names. */
  PixBody(String fn, String rule) {
    this.fn = fn;
    this.rule = rule;
  }

  /** The error for a wrong {@code what}, under {@code ruleOfWhat}. */
  BrasilInterfaceException bad(String what, String ruleOfWhat) {
    return new BrasilInterfaceException(
        ErrorKind.INVALID_INPUT, fn, ruleOfWhat, fn + ": bad " + what);
  }

  /** The error for a wrong {@code what}, under the general rule. */
  BrasilInterfaceException bad(String what) {
    return bad(what, rule);
  }

  /** The object of the whole body. Text that is not JSON, or another value, is refused. */
  Map<?, ?> parse(@Nullable String body) {
    if (body == null
        || (body.length() > MAX_CODE_POINTS
            && body.codePointCount(0, body.length()) > MAX_CODE_POINTS)) {
      throw bad("body");
    }
    @Nullable Object value = JsonReader.parse(body);
    if (value == JsonReader.INVALID) {
      throw bad("body");
    }
    return object(value, "body");
  }

  /** The value as an object, or the general rule breaks. */
  Map<?, ?> object(@Nullable Object value, String what) {
    if (value instanceof Map<?, ?> map) {
      return map;
    }
    throw bad(what);
  }

  /** An object inside {@code node}, empty when it is absent or null. */
  Map<?, ?> child(Map<?, ?> node, String name) {
    @Nullable Object value = node.get(name);
    return value == null ? Map.of() : object(value, name);
  }

  /**
   * The objects of a list, or empty when the list is absent or null. A value that is not a list
   * breaks {@code ruleOfList}.
   */
  Optional<List<Map<?, ?>>> list(Map<?, ?> node, String name, String ruleOfList) {
    @Nullable Object value = node.get(name);
    if (value == null) {
      return Optional.empty();
    }
    if (!(value instanceof List<?> items)) {
      throw bad(name, ruleOfList);
    }
    List<Map<?, ?>> out = new ArrayList<>();
    for (Object item : items) {
      out.add(object(item, name));
    }
    return Optional.of(out);
  }

  /** As {@link #list(Map, String, String)}, with the general rule for a list that is not one. */
  Optional<List<Map<?, ?>>> list(Map<?, ?> node, String name) {
    return list(node, name, rule);
  }

  /**
   * The text of a field, or empty when it is absent or null. Empty text or another type is refused.
   */
  Optional<String> optional(Map<?, ?> node, String name) {
    @Nullable Object value = node.get(name);
    if (value == null) {
      return Optional.empty();
    }
    if (value instanceof String text && !text.isEmpty()) {
      return Optional.of(text);
    }
    throw bad(name);
  }

  /** The text of a required field. */
  String text(Map<?, ?> node, String name) {
    return optional(node, name).orElseThrow(() -> bad(name));
  }

  /** An amount in reais, as it comes, when the field is there. */
  Optional<String> optionalAmount(Map<?, ?> node, String name) {
    return optional(node, name).map(value -> amount(name, value));
  }

  /** A required amount in reais, as it comes. */
  String amount(Map<?, ?> node, String name) {
    return amount(name, text(node, name));
  }

  private String amount(String name, String value) {
    if (!AMOUNT.matcher(value).matches()) {
      throw bad(name);
    }
    return value;
  }
}
