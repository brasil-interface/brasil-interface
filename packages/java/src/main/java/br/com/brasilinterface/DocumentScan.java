package br.com.brasilinterface;

import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * Finds and masks the CPF and CNPJ in a text (documentScan.R1 to R10). A document written in
 * another form, such as with spaces, is not found, and about 1 in 100 other 11-digit numbers passes
 * as a CPF. Use it as help, not as proof that a text is clean.
 */
public final class DocumentScan {
  private static final int MAX_CODE_POINTS = 1_000_000; // documentScan.R1
  // R2 to R4: a CNPJ (group 1) or a CPF, each printed separator optional, with no ASCII letter or
  // digit next to it.
  private static final Pattern CANDIDATE =
      Pattern.compile(
          "(?<![0-9A-Za-z])"
              + "(?:([0-9A-Za-z]{2}\\.?[0-9A-Za-z]{3}\\.?[0-9A-Za-z]{3}/?[0-9A-Za-z]{4}-?[0-9]{2})"
              + "|[0-9]{3}\\.?[0-9]{3}\\.?[0-9]{3}-?[0-9]{2})"
              + "(?![0-9A-Za-z])");
  // R9: no source gives a CNPJ mask, so the whole number is covered (DEC-403).
  private static final String CNPJ_MASK = "**.***.***/****-**";

  private DocumentScan() {}

  /** A CPF or CNPJ found in a text: its type, canonical value, and place in code points (R7). */
  public record DocumentMatch(String type, String value, int start, int end) {}

  /** A valid match with its place as string indices. */
  private record Found(String type, String value, int from, int to) {}

  /**
   * The valid CPFs and CNPJs in a text, in text order (documentScan.R7). Throws {@link
   * BrasilInterfaceException} with {@code INVALID_INPUT} for null or a text over 1,000,000 code
   * points.
   */
  public static List<DocumentMatch> find(@Nullable String text) {
    String s = textOf("documentScan.find", text);
    List<DocumentMatch> out = new ArrayList<>();
    int index = 0; // string index after the last match
    int position = 0; // the code point at that index
    for (Found f : scan(s)) {
      int start = position + s.codePointCount(index, f.from());
      position = start + s.codePointCount(f.from(), f.to());
      index = f.to();
      out.add(new DocumentMatch(f.type(), f.value(), start, position));
    }
    return out;
  }

  /**
   * The text with each valid CPF as {@code ***.ddd.ddd-**} and each valid CNPJ with no digit in
   * view (documentScan.R9). The rest does not change. Throws as {@link #find} does.
   */
  public static String mask(@Nullable String text) {
    String s = textOf("documentScan.mask", text);
    StringBuilder out = new StringBuilder(s.length());
    int index = 0;
    for (Found f : scan(s)) {
      out.append(s, index, f.from());
      out.append(
          "cpf".equals(f.type())
              ? Cpf.format(f.value(), Cpf.FormatOptions.obfuscate())
              : CNPJ_MASK);
      index = f.to();
    }
    return out.append(s, index, s.length()).toString();
  }

  /** The value itself when it is text of at most 1,000,000 code points (documentScan.R1). */
  private static String textOf(String fn, @Nullable String text) {
    if (text == null) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, fn, "documentScan.R1", fn + ": text is not a string");
    }
    // A code point is at most two UTF-16 units, so the count only runs for a long text.
    if (text.length() > MAX_CODE_POINTS
        && text.codePointCount(0, text.length()) > MAX_CODE_POINTS) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT,
          fn,
          "documentScan.R1",
          fn + ": text is over 1,000,000 code points");
    }
    // C-NORM-1: a lone surrogate is not text. A valid pair reads as one code point, above the
    // range.
    if (text.codePoints()
        .anyMatch(c -> c >= Character.MIN_SURROGATE && c <= Character.MAX_SURROGATE)) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, fn, "documentScan.R1", fn + ": text has a lone surrogate");
    }
    return text;
  }

  /** The valid matches of a text, left to right (R5, R6). */
  private static List<Found> scan(String text) {
    List<Found> found = new ArrayList<>();
    Matcher m = CANDIDATE.matcher(text);
    int from = 0;
    while (m.find(from)) {
      boolean cnpj = m.group(1) != null;
      String value = cnpj ? Cnpj.parse(m.group()) : Cpf.parse(m.group());
      boolean valid = cnpj ? Cnpj.isValid(value) : Cpf.isValid(value);
      if (valid && !value.chars().allMatch(c -> c == '0')) {
        found.add(new Found(cnpj ? "cnpj" : "cpf", value, m.start(), m.end()));
        from = m.end();
      } else {
        from = m.start() + 1;
      }
    }
    return found;
  }
}
