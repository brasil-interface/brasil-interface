package br.com.brasilinterface;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;

/**
 * The holiday rows of the national and state calendars, and the day each row gives in a year
 * (date.R1 to R13).
 */
final class Holidays {
  private static final List<HolidayRow> ROWS =
      Rows.of(Data.DATE_HOLIDAYS).stream()
          .map(c -> new HolidayRow(c[0], c[1], c[2], c[3], c[4], c[5]))
          .toList();

  private Holidays() {}

  /**
   * One row of the holiday table: the scope, the rule that gives the day, its validity, and the
   * answer.
   */
  record HolidayRow(
      String uf, String rule, String validFrom, String validUntil, String answer, String name) {}

  /**
   * National rows and the UF's. A UF with a row on hold is unsupported for every date. {@code
   * holdRule} is the rule of that error.
   */
  static List<HolidayRow> rowsFor(String fn, Optional<String> uf, String holdRule) {
    String scope = uf.isEmpty() ? "BR" : Uf.of(fn, uf.get());
    List<HolidayRow> rows =
        ROWS.stream().filter(r -> "BR".equals(r.uf()) || r.uf().equals(scope)).toList();
    if (rows.stream().anyMatch(r -> "unsupported".equals(r.answer()))) {
      throw new BrasilInterfaceException(
          ErrorKind.UNSUPPORTED, fn, holdRule, fn + ": the holidays of " + scope + " are on hold");
    }
    return rows.stream().filter(r -> "holiday".equals(r.answer())).toList();
  }

  /**
   * The ISO date a row gives in a year, or empty when its law is not in force on that date
   * (date.R5).
   */
  static Optional<String> dateOf(HolidayRow row, int year) {
    return dayOf(row, year).stream().mapToObj(IsoDate::isoDate).findFirst();
  }

  /** The day a row gives in a year, or empty when its law is not in force on that day (date.R5). */
  static OptionalLong dayOf(HolidayRow row, int year) {
    long day = dayOfRule(row.rule(), year);
    String date = IsoDate.isoDate(day);
    String from = row.validFrom().isEmpty() ? date : row.validFrom();
    String until = row.validUntil().isEmpty() ? date : row.validUntil();
    boolean inForce = from.compareTo(date) <= 0 && date.compareTo(until) <= 0;
    return inForce ? OptionalLong.of(day) : OptionalLong.empty();
  }

  /**
   * The day a row's rule gives in a year: {@code MM-DD}, {@code easter+n}, {@code easter-n} or
   * date.R13.
   */
  private static long dayOfRule(String rule, int year) {
    if (rule.startsWith("easter")) {
      return easter(year) + Integer.parseInt(rule.substring("easter".length()));
    }
    if ("date.R13".equals(rule)) {
      // SC, 25 November: a weekday moves to the next Sunday (date.R13).
      long day = dayIn(year, 11, 25);
      int w = Math.floorMod(day + 4, 7);
      return w == 0 || w == 6 ? day : day + 7 - w;
    }
    return dayIn(year, Integer.parseInt(rule.substring(0, 2)), Integer.parseInt(rule.substring(3)));
  }

  /** Easter Sunday of a year, as a day (date.R11: Meeus, Jones and Butcher). */
  static long easter(int year) {
    int a = year % 19;
    int b = year / 100;
    int c = year % 100;
    int g = (b - (b + 8) / 25 + 1) / 3;
    int h = (19 * a + b - b / 4 - g + 15) % 30;
    int l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - (c % 4)) % 7;
    int m = (a + 11 * h + 22 * l) / 451;
    int n = h + l - 7 * m + 114;
    return dayIn(year, n / 31, n % 31 + 1);
  }

  /** The day of a calendar date, as a count of days from 1970-01-01. */
  static long dayIn(int year, int month, int day) {
    return LocalDate.of(year, month, day).toEpochDay();
  }
}
