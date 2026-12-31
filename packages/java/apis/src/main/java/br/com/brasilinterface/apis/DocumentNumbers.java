package br.com.brasilinterface.apis;

import java.util.Locale;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** CNPJ, CPF and NF-e key checks (cnpj.R7, cpf, nfeKey), as apis does not depend on core. */
final class DocumentNumbers {
  // Checked before folding: toUpperCase would turn U+017F into S.
  private static final Pattern CNPJ = Pattern.compile("[0-9A-Za-z]{12}[0-9]{2}");
  private static final Pattern CPF = Pattern.compile("(?!([0-9])\\1{10})[0-9]{11}");
  private static final Pattern NFE_KEY = Pattern.compile("[0-9]{6}[0-9A-Za-z]{12}[0-9]{26}");

  private DocumentNumbers() {}

  /** The 14 characters of a valid CNPJ, letters included, else null. */
  static @Nullable String cnpjOf(@Nullable String value) {
    return valid(CNPJ, bare(value, "[ ./-]"), 2, 8);
  }

  /** The 11 digits of a valid CPF, else null. */
  static @Nullable String cpfOf(@Nullable String value) {
    return valid(CPF, bare(value, "[ .-]"), 2, 10);
  }

  /** The 44 characters of a valid NF-e key, of any model, else null. */
  static @Nullable String nfeKeyOf(@Nullable String value) {
    return valid(NFE_KEY, bare(value, " "), 1, 8);
  }

  /** The value without its mask, or empty when it is null or too long (C-NORM-8). */
  private static String bare(@Nullable String value, String separators) {
    return Text.withinCap(value) ? Text.trimmed(value).replaceAll(separators, "") : "";
  }

  /**
   * The text in capital letters when it has the shape and its last {@code count} characters are the
   * mod-11 digits of what comes before each.
   */
  private static @Nullable String valid(Pattern shape, String text, int count, int cycle) {
    if (!shape.matcher(text).matches()) {
      return null;
    }
    String upper = text.toUpperCase(Locale.ROOT);
    for (int at = upper.length() - count; at < upper.length(); at++) {
      if (upper.charAt(at) != checkDigit(upper.substring(0, at), cycle)) {
        return null;
      }
    }
    return upper;
  }

  /** The mod-11 digit. Weights start at 2 on the right, and again after {@code cycle}. */
  private static char checkDigit(String body, int cycle) {
    int total = 0;
    for (int i = 0; i < body.length(); i++) {
      total += (body.charAt(body.length() - 1 - i) - '0') * (i % cycle + 2);
    }
    int digit = 11 - total % 11;
    return (char) ('0' + (digit < 10 ? digit : 0));
  }
}
