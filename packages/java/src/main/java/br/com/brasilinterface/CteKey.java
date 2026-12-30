package br.com.brasilinterface;

import java.util.Map;
import org.jspecify.annotations.Nullable;

/** CT-e access key: 44 characters, the NF-e layout with a CT-e model (cteKey.R1 to R17). */
public final class CteKey {
  private static final TransportKey.Kind KIND =
      TransportKey.kind("cteKey", Map.of("57", "134578", "64", "1278", "67", "1578"), 2009);

  private CteKey() {}

  /** The fields of a valid CT-e access key (cteKey.R7, R8). */
  public record CteKeyInfo(
      String uf,
      String yearMonth,
      String issuer,
      String model,
      String series,
      String number,
      String emissionType,
      String numericCode,
      String checkDigit) {}

  /** The fields {@link #build} takes, all text (cteKey.R11). Null is refused by its rule. */
  public record CteKeyInput(
      @Nullable String uf,
      @Nullable String yearMonth,
      @Nullable String issuer,
      @Nullable String model,
      @Nullable String series,
      @Nullable String number,
      @Nullable String emissionType,
      @Nullable String numericCode) {}

  /**
   * Whether the value is a CT-e access key (cteKey.R1 to R6). Never throws for a bad value; a null
   * value is {@code false}.
   */
  public static boolean isValid(@Nullable String value) {
    return TransportKey.isValid(KIND, value);
  }

  /**
   * Formats in groups of four separated by a space (cteKey.R9). Checks the shape and the model, not
   * the digit.
   */
  public static String format(@Nullable String value) {
    return TransportKey.format(KIND, value);
  }

  /**
   * The 44-character canonical form (cteKey.R10). Checks the shape and the model, not the digit.
   */
  public static String parse(@Nullable String value) {
    return TransportKey.parse(KIND, value);
  }

  /** The fields of a valid CT-e access key (cteKey.R6 to R8). Throws for an invalid value. */
  public static CteKeyInfo getInfo(@Nullable String value) {
    TransportKey.Fields f = TransportKey.readKey(KIND, value);
    return new CteKeyInfo(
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
   * A CT-e access key from its fields, with its check digit (cteKey.R11 to R17). Throws for the
   * first wrong field.
   */
  public static String build(@Nullable CteKeyInput fields) {
    if (fields == null) {
      throw TransportKey.noFields(KIND);
    }
    return TransportKey.build(
        KIND,
        fields.uf(),
        fields.yearMonth(),
        fields.issuer(),
        fields.model(),
        fields.series(),
        fields.number(),
        fields.emissionType(),
        fields.numericCode());
  }
}
