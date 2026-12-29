package br.com.brasilinterface;

import java.util.Map;
import org.jspecify.annotations.Nullable;

/** MDF-e access key: 44 characters, the NF-e layout with model 58 (mdfeKey.R1 to R17). */
public final class MdfeKey {
  private static final TransportKey.Kind KIND =
      TransportKey.kind("mdfeKey", Map.of("58", "123"), 2012);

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
   * An MDF-e access key from its fields, with its check digit (mdfeKey.R11 to R17). Throws for the
   * first wrong field.
   */
  public static String build(@Nullable MdfeKeyInput fields) {
    if (fields == null) {
      throw TransportKey.noFields(KIND);
    }
    return TransportKey.build(
        KIND,
        fields.uf(),
        fields.yearMonth(),
        fields.issuer(),
        "58",
        fields.series(),
        fields.number(),
        fields.emissionType(),
        fields.numericCode());
  }
}
