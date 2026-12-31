package br.com.brasilinterface;

import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** The minimum freight floor of ANTT for a full-load truck trip (freight.R1 to R7). */
public final class Freight {
  private static final String FN = "freight.calculate";
  private static final Pattern DISTANCE =
      Pattern.compile("(?<whole>[0-9]{1,6})(?:\\.(?<places>[0-9]{1,3}))?");
  private static final List<String[]> ROWS = Rows.of(FreightFreightData.ROWS);

  /** One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01. */
  private static final long CENT = 10_000_000L;

  private Freight() {}

  /**
   * A trip for {@link #calculate}. Use an empty Optional for a field left out.
   *
   * @param date the day of the trip, {@code YYYY-MM-DD}
   * @param table the ANTT table: {@code A}, {@code B}, {@code C} or {@code D} (freight.R5)
   * @param cargo the cargo type, like {@code granel_solido} (freight.R5)
   * @param axles every axle of the vehicle combination, 2 or more (freight.R4)
   * @param distanceKm the loaded distance, like {@code "300"} or {@code "123.4"}
   * @param emptyReturnKm the distance of the empty return, when its payment is due
   */
  public record FreightInput(
      @Nullable String date,
      @Nullable String table,
      @Nullable String cargo,
      long axles,
      @Nullable String distanceKm,
      Optional<String> emptyReturnKm) {}

  /**
   * What {@link #calculate} returns.
   *
   * @param floor the minimum freight floor in reais: {@code "3289.82"}
   * @param ccd the distance coefficient, in reais per kilometre
   * @param cc the loading and unloading coefficient, in reais
   * @param axles the axle column used, which can differ from the count asked (freight.R4)
   * @param act the official act of the table
   * @param validFrom the first day of the table
   * @param validUntil the last day of the table
   */
  public record FreightResult(
      String floor,
      String ccd,
      String cc,
      long axles,
      String act,
      String validFrom,
      String validUntil) {}

  /**
   * The minimum price of a full-load truck trip, by the ANTT table in force on the day (freight.R3,
   * freight.R6). The toll is not part of it and is paid on top. Throws {@link
   * BrasilInterfaceException}: {@code invalid_input} for a bad {@code date}, {@code out_of_range}
   * for a day with no official table in this version, {@code invalid_argument} for any other bad
   * field.
   */
  public static FreightResult calculate(@Nullable FreightInput fields) {
    if (fields == null) {
      throw bad("fields", "freight.R1", "fields is required");
    }
    String date = fields.date();
    if (date == null || IsoDate.parseDay(date).isEmpty()) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, FN, "freight.R1", FN + ": date is not a real YYYY-MM-DD day");
    }
    long loaded = metresOf(fields.distanceKm()).orElse(0);
    if (loaded == 0) {
      throw bad("distanceKm", "freight.R2", "distanceKm must be above zero, like 123.4");
    }
    Optional<String> emptyReturnKm = fields.emptyReturnKm(); // the caller can pass null
    long empty =
        metresOf(emptyReturnKm == null ? "0" : emptyReturnKm.orElse("0"))
            .orElseThrow(
                () -> bad("emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4"));
    String[] row = rowFor(date, fields);
    String ccd = row[6];
    String cc = row[7];
    // At most 10^9 m x 192 x a coefficient of 6 digits: far below 2^63.
    long sum = (loaded * 100 + empty * 92) * digits(ccd) + digits(cc) * CENT;
    String floor = BigDecimal.valueOf((sum + CENT / 2) / CENT, 2).toPlainString(); // R7
    return new FreightResult(floor, ccd, cc, Long.parseLong(row[5]), row[2], row[0], row[1]);
  }

  /** The coefficients in force on {@code date} for the vehicle and the cargo (R3 to R5). */
  private static String[] rowFor(String date, FreightInput fields) {
    List<String[]> inForce =
        ROWS.stream().filter(r -> r[0].compareTo(date) <= 0 && date.compareTo(r[1]) <= 0).toList();
    if (inForce.isEmpty()) {
      throw new BrasilInterfaceException(
          ErrorKind.OUT_OF_RANGE,
          FN,
          "freight.R3",
          FN + ": no official table for this date in this version");
    }
    long axles = fields.axles();
    if (axles < 2) {
      throw bad("axles", "freight.R4", "axles must be a whole number, 2 or more");
    }
    List<String[]> ofTable = inForce.stream().filter(r -> r[3].equals(fields.table())).toList();
    if (ofTable.isEmpty()) {
      throw bad("table", "freight.R5", "table must be A, B, C or D");
    }
    List<String[]> ofCargo = ofTable.stream().filter(r -> r[4].equals(fields.cargo())).toList();
    if (ofCargo.isEmpty()) {
      throw bad("cargo", "freight.R5", "unknown cargo type");
    }
    // From fewer to more axles: the last column up to the count asked, or else the first one (R4).
    return ofCargo.stream()
        .filter(r -> Long.parseLong(r[5]) <= axles)
        .reduce((lower, higher) -> higher)
        .orElse(ofCargo.get(0));
  }

  /** A distance in metres (R2), or empty when it is not one. */
  private static OptionalLong metresOf(@Nullable String text) {
    if (text == null) {
      return OptionalLong.empty();
    }
    Matcher m = DISTANCE.matcher(text);
    if (!m.matches()) {
      return OptionalLong.empty();
    }
    String places = Optional.ofNullable(m.group("places")).orElse("");
    return OptionalLong.of(Long.parseLong(m.group("whole") + (places + "000").substring(0, 3)));
  }

  /** A coefficient of the table without its point. */
  private static long digits(String coefficient) {
    return Long.parseLong(coefficient.replace(".", ""));
  }

  private static BrasilInterfaceException bad(String field, String rule, String message) {
    return BrasilInterfaceException.badArgument(FN, field, rule, FN + ": " + message);
  }
}
