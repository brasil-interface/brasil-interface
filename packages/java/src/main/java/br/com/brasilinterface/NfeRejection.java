package br.com.brasilinterface;

import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** NF-e/NFC-e SEFAZ status and rejection codes (cStat): 3 or 4 digits (nfeRejection.R1-R3). */
public final class NfeRejection {
  // C-NORM-3: the space is the only separator. Any other character is never a digit (R1).
  private static final Normalise.Shape SHAPE =
      new Normalise.Shape(" ", false, Pattern.compile("[0-9]{3,4}"), "nfeRejection.R1");
  private static final List<NfeRejectionInfo> ROWS = rows(NfeRejectionNfeRejectionData.ROWS);

  private NfeRejection() {}

  /**
   * The record of a cStat code: the three- or four-digit code, the category (processing, rejected,
   * or denied), the official message, and optional actionable fix guidance (nfeRejection.R2, R3).
   */
  public record NfeRejectionInfo(
      String code, String category, String message, Optional<String> fix) {}

  /**
   * Whether the value is one of the 1,113 codes of the bundled table, after the shape check
   * (nfeRejection.R2). False can also mean a newer SEFAZ code not yet in the bundled table. Never
   * throws for a bad value.
   */
  public static boolean isValid(@Nullable String value) {
    return get(value).isPresent();
  }

  /**
   * The record of a code, or empty when the value is not in the bundled table (C-NULL-1). Empty can
   * also mean a newer SEFAZ code not yet in the bundled table. Never throws.
   */
  public static Optional<NfeRejectionInfo> get(@Nullable String value) {
    return Normalise.canonical(value, SHAPE)
        .flatMap(s -> ROWS.stream().filter(r -> r.code().equals(s)).findFirst());
  }

  private static List<NfeRejectionInfo> rows(List<String> blocks) {
    return Rows.of(blocks).stream()
        .map(c -> new NfeRejectionInfo(c[0], c[1], c[2], Rows.optional(c[3])))
        .toList();
  }
}
