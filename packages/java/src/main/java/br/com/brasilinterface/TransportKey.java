package br.com.brasilinterface;

import java.util.Map;
import java.util.function.Function;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * The access key layout of the transport documents (cteKey, mdfeKey): the NF-e layout and check
 * digit, a model (R5), and the fields of R7 to R17. The two public classes are thin layers on top.
 */
final class TransportKey {
  private static final String MASK = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd";
  // The 27 IBGE codes of the UFs (R12).
  private static final Pattern UF = Pattern.compile("(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])");
  private static final Pattern YEAR_MONTH = Pattern.compile("20[0-9]{2}-(?:0[1-9]|1[0-2])");
  private static final Pattern PADDED_CPF = Pattern.compile("000[0-9]{11}");
  private static final Pattern ZEROS = Pattern.compile("0+");
  private static final Pattern SERIES = Pattern.compile("[0-9]{1,3}");
  private static final Pattern NUMBER = Pattern.compile("(?!0+\\z)[0-9]{1,9}");
  private static final Pattern NUMERIC_CODE = Pattern.compile("[0-9]{8}");

  /**
   * What differs between the areas: the prefix of their functions and rules (domain), their models
   * with the emission types of each (R5, R16), their first year (R13), and the shape of the key
   * (R1, R2, R4).
   */
  record Kind(String domain, Map<String, String> models, int firstYear, Normalise.Shape shape) {}

  /** The fields of a valid key, by position (R7). */
  record Fields(
      String uf,
      String yearMonth,
      String issuer,
      String model,
      String series,
      String number,
      String emissionType,
      String numericCode,
      String checkDigit) {}

  private TransportKey() {}

  /** The kind of an area: its models and first year, with the shape of R1, R2 and R4. */
  static Kind kind(String domain, Map<String, String> models, int firstYear) {
    Normalise.Shape shape =
        new Normalise.Shape(
            " ",
            true,
            Pattern.compile("[0-9]{6}[A-Z0-9]{12}[0-9]{26}"),
            domain + ".R4",
            new Normalise.Steps(
                domain + ".R2", domain + ".R1", domain + ".R1", Normalise.UPPER_ALNUM, 44));
    return new Kind(domain, models, firstYear, shape);
  }

  static boolean isValid(Kind kind, @Nullable String value) {
    return Normalise.canonical(value, kind.shape())
        .filter(s -> kind.models().containsKey(model(s)) && checkDigitOk(s))
        .isPresent();
  }

  static String format(Kind kind, @Nullable String value) {
    return Digits.mask(MASK, canonical(kind, kind.domain() + ".format", value));
  }

  static String parse(Kind kind, @Nullable String value) {
    return canonical(kind, kind.domain() + ".parse", value);
  }

  static Fields readKey(Kind kind, @Nullable String value) {
    String fn = kind.domain() + ".getInfo";
    String s = canonical(kind, fn, value);
    if (!checkDigitOk(s)) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_CHECK_DIGIT,
          fn,
          kind.domain() + ".R6",
          fn + ": check digit does not match");
    }
    return new Fields(
        s.substring(0, 2),
        "20" + s.substring(2, 4) + "-" + s.substring(4, 6),
        s.substring(6, 20),
        model(s),
        s.substring(22, 25),
        s.substring(25, 34),
        s.substring(34, 35),
        s.substring(35, 43),
        s.substring(43));
  }

  /**
   * The key of the fields, in the order of the key (R11). The first one that is wrong throws, with
   * its rule and its spec name. {@code model} is checked against the models of the kind (R5), and
   * the emission type against its model.
   */
  static String build(
      Kind kind,
      @Nullable String uf,
      @Nullable String yearMonth,
      @Nullable String issuer,
      @Nullable String model,
      @Nullable String series,
      @Nullable String number,
      @Nullable String emissionType,
      @Nullable String numericCode) {
    String fn = kind.domain() + ".build";
    String head =
        part(kind, fn, "uf", "R12", uf, s -> UF.matcher(s).matches() ? s : null)
            + part(kind, fn, "yearMonth", "R13", yearMonth, s -> yearMonthPart(kind, s))
            + part(kind, fn, "issuer", "R14", issuer, TransportKey::issuerPart);
    String modelPart =
        part(kind, fn, "model", "R5", model, s -> kind.models().containsKey(s) ? s : null);
    String tail =
        part(kind, fn, "series", "R15", series, s -> SERIES.matcher(s).matches() ? pad(s, 3) : null)
            + part(
                kind,
                fn,
                "number",
                "R15",
                number,
                s -> NUMBER.matcher(s).matches() ? pad(s, 9) : null)
            + part(
                kind,
                fn,
                "emissionType",
                "R16",
                emissionType,
                s ->
                    s.length() == 1 && kind.models().getOrDefault(modelPart, "").contains(s)
                        ? s
                        : null)
            + part(
                kind,
                fn,
                "numericCode",
                "R17",
                numericCode,
                s -> NUMERIC_CODE.matcher(s).matches() ? s : null);
    String body = head + modelPart + tail;
    return body + Digits.keyCheckDigit(body);
  }

  /** The error of {@code build} for a record that is null (R11, field {@code fields}). */
  static BrasilInterfaceException noFields(Kind kind) {
    String fn = kind.domain() + ".build";
    return BrasilInterfaceException.badArgument(
        fn, "fields", kind.domain() + ".R11", fn + ": fields is missing");
  }

  /**
   * The text a field adds to the key, read by {@code read}, or the error of its rule: R11 when the
   * field is null, else {@code rule} (a rule of the kind).
   */
  private static String part(
      Kind kind,
      String fn,
      String name,
      String rule,
      @Nullable String value,
      Function<String, @Nullable String> read) {
    String text = value == null ? null : read.apply(value);
    if (text == null) {
      String id = value == null ? "R11" : rule;
      throw BrasilInterfaceException.badArgument(
          fn, name, kind.domain() + "." + id, fn + ": " + name + " is wrong");
    }
    return text;
  }

  /**
   * The canonical form, or invalid_input naming the rule the value breaks: R1, R2 or R4 by shape,
   * then R5.
   */
  private static String canonical(Kind kind, String fn, @Nullable String value) {
    String s = Normalise.require(fn, value, kind.shape());
    if (!kind.models().containsKey(model(s))) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, fn, kind.domain() + ".R5", fn + ": value has the wrong model");
    }
    return s;
  }

  /** The model, positions 21 and 22 (R5). */
  private static String model(String s) {
    return s.substring(20, 22);
  }

  /** Whether position 44 is the check digit of the first 43 characters (R6). */
  private static boolean checkDigitOk(String s) {
    return Digits.value(s.charAt(43)) == Digits.keyCheckDigit(s.substring(0, 43));
  }

  /** The two digits of the year and the two of the month, from {@code YYYY-MM} (R13). */
  private static @Nullable String yearMonthPart(Kind kind, String s) {
    boolean ok =
        YEAR_MONTH.matcher(s).matches() && Integer.parseInt(s.substring(0, 4)) >= kind.firstYear();
    return ok ? s.substring(2, 4) + s.substring(5) : null;
  }

  /**
   * The 14 characters of an issuer: a CNPJ, or a CPF after three zeros (R14). Null when it is
   * neither, or all zeros.
   */
  private static @Nullable String issuerPart(String value) {
    if (Cnpj.isValid(value)) {
      String company = Cnpj.parse(value);
      return ZEROS.matcher(company).matches() ? null : company;
    }
    String person = PADDED_CPF.matcher(value).matches() ? value.substring(3) : value;
    return Cpf.isValid(person) ? "000" + Cpf.parse(person) : null;
  }

  /** {@code s} padded on the left with zeros to {@code width} characters. */
  private static String pad(String s, int width) {
    return "0".repeat(width - s.length()) + s;
  }
}
