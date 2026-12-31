package br.com.brasilinterface;

import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** CNES health facility types: 1 or 2 ASCII digits, left-zero-padded to 2 (cnesType.R1-R4). */
public final class CnesType {
  private static final Normalise.Shape SHAPE =
      new Normalise.Shape("", false, Pattern.compile("[0-9]{1,2}"), "cnesType.R1");
  private static final List<CnesTypeInfo> ROWS =
      Rows.of(CnesTypeCnesTypeData.ROWS).stream().map(c -> new CnesTypeInfo(c[0], c[1])).toList();

  private CnesType() {}

  /** A CNES facility type: the 2-digit code and its verbatim description (cnesType.R2, R3). */
  public record CnesTypeInfo(String code, String description) {}

  /**
   * Whether the value is one of the 39 CNES facility type codes (cnesType.R1, R2). Never throws.
   */
  public static boolean isValid(@Nullable String value) {
    return get(value).isPresent();
  }

  /**
   * The record of a CNES facility type code, or empty when invalid (cnesType.R1-R3, C-NULL-1).
   * Never throws.
   */
  public static Optional<CnesTypeInfo> get(@Nullable String value) {
    return Normalise.canonical(value, SHAPE)
        .map(s -> s.length() == 1 ? "0" + s : s)
        .flatMap(code -> ROWS.stream().filter(r -> r.code().equals(code)).findFirst());
  }

  /** All 39 CNES facility types, in ascending code order (cnesType.R2, R4, C-NULL-2). */
  public static List<CnesTypeInfo> list() {
    return ROWS;
  }
}
