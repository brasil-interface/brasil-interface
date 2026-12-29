package br.com.brasilinterface;

import java.util.Map;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** MDF-e access key: 44 characters, the NF-e layout with model 58 (mdfeKey.R1 to R18). */
public final class MdfeKey {
  private static final TransportKey.Kind KIND =
      TransportKey.kind("mdfeKey", Map.of("58", "123"), 2012);

  private static final Pattern PERSON_SERIES = Pattern.compile("9[2-6][0-9]");

  private MdfeKey() {}

  /** The fields of a valid MDF-e access key (mdfeKey.R7, R8). */
  public record MdfeKeyInfo(
      String uf,
      String yearMonth,
      String issuer,
      String model,
      String series,
      String number,
      String emissionType,
      String numericCode,
      String checkDigit) {}

  /** The fields {@link #build} takes, all text (mdfeKey.R11). Null is refused by its rule. */
  public record MdfeKeyInput(
      @Nullable String uf,
      @Nullable String yearMonth,
      @Nullable String issuer,
      @Nullable String series,
      @Nullable String number,
      @Nullable String emissionType,
      @Nullable String numericCode) {}

  /**
   * Whether the value is an MDF-e access key (mdfeKey.R1 to R6). Never throws for a bad value; a
   * null value is {@code false}.
   */
  public static boolean isValid(@Nullable String value) {
    return TransportKey.isValid(KIND, value);
  }

  /**
   * Formats in groups of four separated by a space (mdfeKey.R9). Checks the shape and the model,
   * not the digit.
   */
  public static String format(@Nullable String value) {
    return TransportKey.format(KIND, value);
  }

  /**
   * The 44-character canonical form (mdfeKey.R10). Checks the shape and the model, not the digit.
   */
  public static String parse(@Nullable String value) {
    return TransportKey.parse(KIND, value);
  }

  /** The fields of a valid MDF-e access key (mdfeKey.R6 to R8). Throws for an invalid value. */
  public static MdfeKeyInfo getInfo(@Nullable String value) {
    TransportKey.Fields f = TransportKey.readKey(KIND, value);
    return new MdfeKeyInfo(
        f.uf(),
        f.yearMonth(),
        f.issuer(),
        f.model(),
        f.series(),
        f.number(),
        f.emissionType(),
        f.numericCode(),
        f.checkDigit());
  }

  /**
   * An MDF-e access key from its fields, with its check digit (mdfeKey.R11 to R18). Throws for the
   * first wrong field.
   */
  public static String build(@Nullable MdfeKeyInput fields) {
    if (fields == null) {
      throw TransportKey.noFields(KIND);
    }
    String key =
        TransportKey.build(
            KIND,
            fields.uf(),
            fields.yearMonth(),
            fields.issuer(),
            "58",
            fields.series(),
            fields.number(),
            fields.emissionType(),
            fields.numericCode());
    if (!seriesFits(Cnpj.isValid(fields.issuer()), key)) {
      throw BrasilInterfaceException.badArgument(
          "mdfeKey.build",
          "series",
          "mdfeKey.R18",
          "mdfeKey.build: the series does not fit the issuer");
    }
    return key;
  }

  /**
   * Whether the series of the key is one of a company, or of a person: 920 to 969, or any in the
   * emission type 3 (mdfeKey.R18).
   */
  private static boolean seriesFits(boolean company, String key) {
    boolean reserved = PERSON_SERIES.matcher(key.substring(22, 25)).matches();
    return company ? !reserved : reserved || key.charAt(34) == '3';
  }
}
