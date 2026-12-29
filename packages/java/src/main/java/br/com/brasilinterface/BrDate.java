package br.com.brasilinterface;

import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import org.jspecify.annotations.Nullable;

/**
 * Brazilian national and state holidays by ISO date (date.R1 to R16), and business days (R17 to
 * R20).
 */
public final class BrDate {
  private BrDate() {}

  /**
   * Options for {@link #isHoliday(String, IsHolidayOptions)}. An absent UF means national holidays
   * only.
   */
  public static final class IsHolidayOptions {
    private final Optional<String> uf;

    private IsHolidayOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds an {@link IsHolidayOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public IsHolidayOptions build() {
        return new IsHolidayOptions(uf);
      }
    }
  }

  /**
   * Options for {@link #getHolidays(long, GetHolidaysOptions)}. An absent UF means national
   * holidays only.
   */
  public static final class GetHolidaysOptions {
    private final Optional<String> uf;

    private GetHolidaysOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GetHolidaysOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public GetHolidaysOptions build() {
        return new GetHolidaysOptions(uf);
      }
    }
  }

  /**
   * Options for {@link #isBusinessDay(String, IsBusinessDayOptions)}. An absent UF means national
   * holidays only.
   */
  public static final class IsBusinessDayOptions {
    private final Optional<String> uf;

    private IsBusinessDayOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds an {@link IsBusinessDayOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public IsBusinessDayOptions build() {
        return new IsBusinessDayOptions(uf);
      }
    }
  }

  /**
   * Options for {@link #addBusinessDays(String, long, AddBusinessDaysOptions)}. An absent UF means
   * national holidays only.
   */
  public static final class AddBusinessDaysOptions {
    private final Optional<String> uf;

    private AddBusinessDaysOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds an {@link AddBusinessDaysOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public AddBusinessDaysOptions build() {
        return new AddBusinessDaysOptions(uf);
      }
    }
  }

  /**
   * Options for {@link #subBusinessDays(String, long, SubBusinessDaysOptions)}. An absent UF means
   * national holidays only.
   */
  public static final class SubBusinessDaysOptions {
    private final Optional<String> uf;

    private SubBusinessDaysOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link SubBusinessDaysOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public SubBusinessDaysOptions build() {
        return new SubBusinessDaysOptions(uf);
      }
    }
  }

  /**
   * Options for {@link #differenceInBusinessDays(String, String, DifferenceInBusinessDaysOptions)}.
   * An absent UF means national holidays only.
   */
  public static final class DifferenceInBusinessDaysOptions {
    private final Optional<String> uf;

    private DifferenceInBusinessDaysOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link DifferenceInBusinessDaysOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public DifferenceInBusinessDaysOptions build() {
        return new DifferenceInBusinessDaysOptions(uf);
      }
    }
  }

  /** A holiday: its ISO date, its name, and its scope, {@code BR} or a UF. */
  public record Holiday(String date, String name, String scope) {}

  /** Whether the date is a holiday for the UF given, or national only (date.R1 to R5). */
  public static boolean isHoliday(@Nullable String date) {
    return isHoliday(date, IsHolidayOptions.builder().build());
  }

  /** Whether the date is a holiday for the UF given, or national only (date.R1 to R5). */
  public static boolean isHoliday(@Nullable String date, IsHolidayOptions options) {
    List<Holidays.HolidayRow> rows =
        rowsFor("date.isHoliday", options == null ? Optional.empty() : options.uf);
    if (date == null || IsoDate.parseDay(date).isEmpty()) {
      return false;
    }
    int year = Integer.parseInt(date.substring(0, 4));
    return rows.stream().anyMatch(r -> Holidays.dateOf(r, year).filter(date::equals).isPresent());
  }

  /** The holidays of a year for the UF given, or national only, sorted by date (date.R6 to R10). */
  public static List<Holiday> getHolidays(long year) {
    return getHolidays(year, GetHolidaysOptions.builder().build());
  }

  /** The holidays of a year for the UF given, or national only, sorted by date (date.R6 to R10). */
  public static List<Holiday> getHolidays(long year, GetHolidaysOptions options) {
    String fn = "date.getHolidays";
    List<Holidays.HolidayRow> rows = rowsFor(fn, options == null ? Optional.empty() : options.uf);
    if (year < 1 || year > 9999) {
      throw BrasilInterfaceException.badArgument(
          fn, "year", "date.R16", fn + ": year must be 1 to 9999");
    }
    return rows.stream()
        .flatMap(
            r -> Holidays.dateOf(r, (int) year).stream().map(d -> new Holiday(d, r.name(), r.uf())))
        .sorted(
            Comparator.comparing(Holiday::date)
                .thenComparing(Holiday::scope)
                .thenComparing(Holiday::name))
        .toList();
  }

  /**
   * National rows and the UF's. A UF with a row on hold is unsupported for every date (date.R7).
   */
  private static List<Holidays.HolidayRow> rowsFor(String fn, Optional<String> uf) {
    return Holidays.rowsFor(fn, uf, "date.R7");
  }

  /**
   * Whether the date is a business day: Monday to Friday and not a holiday of the scope (date.R17).
   */
  public static boolean isBusinessDay(@Nullable String date) {
    return isBusinessDay(date, IsBusinessDayOptions.builder().build());
  }

  /**
   * As {@link #isBusinessDay(String)}, counting the holidays of the UF given too. A date that is
   * not real is false (DEC-260).
   */
  public static boolean isBusinessDay(@Nullable String date, IsBusinessDayOptions options) {
    BusinessDays days =
        new BusinessDays(
            rowsFor("date.isBusinessDay", options == null ? Optional.empty() : options.uf));
    OptionalLong day = IsoDate.parseDay(date);
    return day.isPresent() && days.isBusiness(day.getAsLong());
  }

  /** The n-th business day after a date. Zero gives the date unchanged (date.R18). */
  public static String addBusinessDays(@Nullable String date, long n) {
    return addBusinessDays(date, n, AddBusinessDaysOptions.builder().build());
  }

  /** As {@link #addBusinessDays(String, long)}, counting the holidays of the UF given too. */
  public static String addBusinessDays(
      @Nullable String date, long n, AddBusinessDaysOptions options) {
    return walk(
        "date.addBusinessDays",
        "date.R18",
        date,
        n,
        options == null ? Optional.empty() : options.uf,
        1);
  }

  /** The n-th business day before a date. Zero gives the date unchanged (date.R19). */
  public static String subBusinessDays(@Nullable String date, long n) {
    return subBusinessDays(date, n, SubBusinessDaysOptions.builder().build());
  }

  /** As {@link #subBusinessDays(String, long)}, counting the holidays of the UF given too. */
  public static String subBusinessDays(
      @Nullable String date, long n, SubBusinessDaysOptions options) {
    return walk(
        "date.subBusinessDays",
        "date.R19",
        date,
        n,
        options == null ? Optional.empty() : options.uf,
        -1);
  }

  /**
   * The business days after the start date up to and including the end date (date.R20). The count
   * is negative when the end date comes first.
   */
  public static long differenceInBusinessDays(
      @Nullable String startDate, @Nullable String endDate) {
    return differenceInBusinessDays(
        startDate, endDate, DifferenceInBusinessDaysOptions.builder().build());
  }

  /** As {@link #differenceInBusinessDays(String, String)}, counting the holidays of the UF too. */
  public static long differenceInBusinessDays(
      @Nullable String startDate,
      @Nullable String endDate,
      DifferenceInBusinessDaysOptions options) {
    String fn = "date.differenceInBusinessDays";
    BusinessDays days =
        new BusinessDays(rowsFor(fn, options == null ? Optional.empty() : options.uf));
    long start = IsoDate.parseDay(startDate).orElseThrow(() -> invalidDate(fn));
    long end = IsoDate.parseDay(endDate).orElseThrow(() -> invalidDate(fn));
    long count = 0;
    for (long day = Math.min(start, end) + 1; day <= Math.max(start, end); day++) {
      if (days.isBusiness(day)) {
        count++;
      }
    }
    return start <= end ? count : -count;
  }

  /**
   * Steps n business days from a date: forward for step 1, back for step -1. The UF, then n, then
   * the date are checked (C-SIG-12). The walk stops at the first day outside the calendar, which is
   * out of range.
   */
  private static String walk(
      String fn, String rule, @Nullable String date, long n, Optional<String> uf, int step) {
    BusinessDays days = new BusinessDays(rowsFor(fn, uf));
    if (n < 0) {
      throw BrasilInterfaceException.badArgument(
          fn, "n", rule, fn + ": n must be a whole number, 0 or more");
    }
    long cur = IsoDate.parseDay(date).orElseThrow(() -> invalidDate(fn));
    long left = n;
    while (left > 0) {
      cur += step;
      if (!IsoDate.inRange(cur)) {
        throw new BrasilInterfaceException(
            ErrorKind.OUT_OF_RANGE,
            fn,
            rule,
            fn + ": the result is outside 0001-01-01 to 9999-12-31");
      }
      if (days.isBusiness(cur)) {
        left--;
      }
    }
    return IsoDate.isoDate(cur);
  }

  private static BrasilInterfaceException invalidDate(String fn) {
    return new BrasilInterfaceException(
        ErrorKind.INVALID_INPUT, fn, "date.R2", fn + ": the date is not a real day");
  }

  private static final List<String> MONTHS =
      List.of(
          "janeiro",
          "fevereiro",
          "março",
          "abril",
          "maio",
          "junho",
          "julho",
          "agosto",
          "setembro",
          "outubro",
          "novembro",
          "dezembro");

  /**
   * The date in words, in lower case: 2024-03-02 is "dois de março de dois mil e vinte e quatro"
   * (date.R22).
   */
  public static String convertToWords(@Nullable String value) {
    String fn = "date.convertToWords";
    if (value == null || IsoDate.parseDay(value).isEmpty()) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, fn, "date.R21", fn + ": value is not an ISO date");
    }
    String day =
        Integer.parseInt(value.substring(8)) == 1
            ? "primeiro"
            : BrNumber.convertToWords(value.substring(8));
    String month = MONTHS.get(Integer.parseInt(value.substring(5, 7)) - 1);
    return day + " de " + month + " de " + BrNumber.convertToWords(value.substring(0, 4));
  }
}
