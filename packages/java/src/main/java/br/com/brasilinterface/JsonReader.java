package br.com.brasilinterface;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.jspecify.annotations.Nullable;

/**
 * A strict JSON reader (RFC 8259) for the bodies of the notifications. The core has no dependency,
 * so it is written here. An object is a map, an array a list, a string text, a number a double, a
 * boolean a Boolean and null is null. Nesting deeper than 64 is refused, which bounds the
 * recursion. Any text that is not one JSON value throws {@link IllegalArgumentException}.
 */
final class JsonReader {
  /** What {@link #parse} returns for a text that is not one JSON value. */
  static final Object INVALID = new Object();

  private static final int MAX_DEPTH = 64;

  private final String text;
  private int at;
  private int depth;

  private JsonReader(String text) {
    this.text = text;
  }

  /**
   * The one JSON value of {@code text}, with spaces allowed around it, or {@link #INVALID} when the
   * text is not one JSON value. A JSON null is null.
   */
  static @Nullable Object parse(String text) {
    JsonReader reader = new JsonReader(text);
    try {
      @Nullable Object value = reader.value();
      reader.skipSpace();
      return reader.at == text.length() ? value : INVALID;
    } catch (IllegalArgumentException e) {
      return INVALID;
    }
  }

  private @Nullable Object value() {
    skipSpace();
    return switch (peek()) {
      case '{' -> object();
      case '[' -> array();
      case '"' -> string();
      case 't' -> literal("true", Boolean.TRUE);
      case 'f' -> literal("false", Boolean.FALSE);
      case 'n' -> literal("null", null);
      default -> number();
    };
  }

  private Map<String, @Nullable Object> object() {
    enter();
    Map<String, @Nullable Object> out = new LinkedHashMap<>();
    expect('{');
    skipSpace();
    if (!take('}')) {
      do {
        skipSpace();
        String name = string();
        skipSpace();
        expect(':');
        out.put(name, value());
        skipSpace();
      } while (take(','));
      expect('}');
    }
    depth--;
    return out;
  }

  private List<@Nullable Object> array() {
    enter();
    List<@Nullable Object> out = new ArrayList<>();
    expect('[');
    skipSpace();
    if (!take(']')) {
      do {
        out.add(value());
        skipSpace();
      } while (take(','));
      expect(']');
    }
    depth--;
    return out;
  }

  private void enter() {
    depth++;
    if (depth > MAX_DEPTH) {
      throw new IllegalArgumentException("nested too deep");
    }
  }

  private String string() {
    expect('"');
    StringBuilder out = new StringBuilder();
    for (char c = next(); c != '"'; c = next()) {
      if (c < 0x20) {
        throw new IllegalArgumentException("control character");
      }
      out.append(c == '\\' ? escape() : c);
    }
    return out.toString();
  }

  /** The character of an escape. A lone surrogate is kept, as JSON.parse keeps it. */
  private char escape() {
    return switch (next()) {
      case '"' -> '"';
      case '\\' -> '\\';
      case '/' -> '/';
      case 'b' -> '\b';
      case 'f' -> '\f';
      case 'n' -> '\n';
      case 'r' -> '\r';
      case 't' -> '\t';
      case 'u' -> unicode();
      default -> throw new IllegalArgumentException("bad escape");
    };
  }

  private char unicode() {
    int code = 0;
    for (int i = 0; i < 4; i++) {
      code = code * 16 + hexValue(next());
    }
    return (char) code;
  }

  private static int hexValue(char c) {
    if (c >= '0' && c <= '9') {
      return c - '0';
    }
    if (c >= 'a' && c <= 'f') {
      return c - 'a' + 10;
    }
    if (c >= 'A' && c <= 'F') {
      return c - 'A' + 10;
    }
    throw new IllegalArgumentException("bad escape");
  }

  /** A number, by the JSON grammar: no leading zero, no empty fraction, no bare sign. */
  private Double number() {
    final int start = at;
    take('-');
    if (!take('0')) {
      digits();
    }
    if (take('.')) {
      digits();
    }
    if (take('e') || take('E')) {
      if (!take('+')) {
        take('-');
      }
      digits();
    }
    return Double.valueOf(text.substring(start, at));
  }

  private void digits() {
    final int start = at;
    while (at < text.length() && text.charAt(at) >= '0' && text.charAt(at) <= '9') {
      at++;
    }
    if (at == start) {
      throw new IllegalArgumentException("digit expected");
    }
  }

  private @Nullable Object literal(String word, @Nullable Object value) {
    if (!text.startsWith(word, at)) {
      throw new IllegalArgumentException("not a value");
    }
    at += word.length();
    return value;
  }

  private char peek() {
    if (at >= text.length()) {
      throw new IllegalArgumentException("unexpected end");
    }
    return text.charAt(at);
  }

  private char next() {
    char c = peek();
    at++;
    return c;
  }

  private boolean take(char c) {
    if (at < text.length() && text.charAt(at) == c) {
      at++;
      return true;
    }
    return false;
  }

  private void expect(char c) {
    if (!take(c)) {
      throw new IllegalArgumentException("expected " + c);
    }
  }

  private void skipSpace() {
    while (at < text.length() && " \t\n\r".indexOf(text.charAt(at)) >= 0) {
      at++;
    }
  }
}
