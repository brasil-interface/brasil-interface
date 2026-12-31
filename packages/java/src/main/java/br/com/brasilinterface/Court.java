package br.com.brasilinterface;

import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * Court, the J.TR code of the CNJ case number: 107 codes, with the name and acronym of each court
 * (court.R1 to R7).
 */
public final class Court {
  private static final Normalise.Shape SHAPE =
      new Normalise.Shape(".- ", false, Pattern.compile("[0-9]{3}"), "court.R4");
  private static final List<CourtInfo> ROWS =
      Rows.of(CourtCourtData.ROWS).stream()
          .map(c -> new CourtInfo(c[0], c[1], c[2], c[3], c[4]))
          .toList();

  private Court() {}

  /**
   * A court or body, as {@link #get} and {@link #list} give it (court.R6): {@code branch} is the J,
   * {@code court} is the TR, and {@code code} is both, with no separator.
   */
  public record CourtInfo(String code, String branch, String court, String acronym, String name) {}

  /** Whether the value is one of the 107 codes (court.R5). Never throws for a bad value. */
  public static boolean isValid(@Nullable String value) {
    return get(value).isPresent();
  }

  /**
   * The court of a J.TR code, or empty when it is not one of the 107 codes (court.R6, C-NULL-1).
   * Never throws.
   */
  public static Optional<CourtInfo> get(@Nullable String value) {
    return Normalise.canonical(value, SHAPE)
        .flatMap(code -> ROWS.stream().filter(r -> r.code().equals(code)).findFirst());
  }

  /** The 107 courts and bodies, in ascending code order (court.R7). */
  public static List<CourtInfo> list() {
    return ROWS;
  }
}
