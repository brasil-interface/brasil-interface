package br.com.brasilinterface;

import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.Set;
import java.util.function.LongPredicate;
import org.jspecify.annotations.Nullable;

/**
 * Due days of deadlines in days, under the three laws of legalDeadline.R1 to R14. The library knows
 * the national and state holidays and the days without court hours that federal law sets. Municipal
 * holidays, optional days off and suspensions by a court act go in {@code closedDays}.
 */
public final class LegalDeadline {
  private LegalDeadline() {}

  /** Options for {@link #getAdministrativeDueDate}. An absent UF means national holidays only. */
  public static final class GetAdministrativeDueDateOptions {
    private final Optional<String> uf;

    private GetAdministrativeDueDateOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GetAdministrativeDueDateOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public GetAdministrativeDueDateOptions build() {
        return new GetAdministrativeDueDateOptions(uf);
      }
    }
  }

  /** Options for {@link #getCivilDueDate}. An absent UF means national holidays only. */
  public static final class GetCivilDueDateOptions {
    private final Optional<String> uf;
    private final boolean federalCourt;

    private GetCivilDueDateOptions(Optional<String> uf, boolean federalCourt) {
      this.uf = uf;
      this.federalCourt = federalCourt;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GetCivilDueDateOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();
      private boolean federalCourt;

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /**
       * Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). Default
       * false.
       */
      public Builder federalCourt(boolean value) {
        this.federalCourt = value;
        return this;
      }

      /** Builds the options. */
      public GetCivilDueDateOptions build() {
        return new GetCivilDueDateOptions(uf, federalCourt);
      }
    }
  }

  /** Options for {@link #getCriminalDueDate}. An absent UF means national holidays only. */
  public static final class GetCriminalDueDateOptions {
    private final Optional<String> uf;
    private final boolean federalCourt;

    private GetCriminalDueDateOptions(Optional<String> uf, boolean federalCourt) {
      this.uf = uf;
      this.federalCourt = federalCourt;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GetCriminalDueDateOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();
      private boolean federalCourt;

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /**
       * Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). Default
       * false.
       */
      public Builder federalCourt(boolean value) {
        this.federalCourt = value;
        return this;
      }

      /** Builds the options. */
      public GetCriminalDueDateOptions build() {
        return new GetCriminalDueDateOptions(uf, federalCourt);
      }
    }
  }

  /** Options for {@link #getUrgentCriminalDueDate}. An absent UF means national holidays only. */
  public static final class GetUrgentCriminalDueDateOptions {
    private final Optional<String> uf;
    private final boolean federalCourt;

    private GetUrgentCriminalDueDateOptions(Optional<String> uf, boolean federalCourt) {
      this.uf = uf;
      this.federalCourt = federalCourt;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GetUrgentCriminalDueDateOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();
      private boolean federalCourt;

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /**
       * Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). Default
       * false.
       */
      public Builder federalCourt(boolean value) {
        this.federalCourt = value;
        return this;
      }

      /** Builds the options. */
      public GetUrgentCriminalDueDateOptions build() {
        return new GetUrgentCriminalDueDateOptions(uf, federalCourt);
      }
    }
  }

  /**
   * The due day of a deadline in business days, under the CPC and the CLT (legalDeadline.R7). The
   * start day {@code date} is not counted, and 20 December to 20 January suspends the count. {@code
   * closedDays} lists the days without court hours that federal and state law do not set: municipal
   * holidays, optional days off, suspensions. Pass an empty list for none. The list is not changed.
   *
   * <p>Throws {@link BrasilInterfaceException}: {@code INVALID_INPUT} for a bad date, {@code
   * INVALID_ARGUMENT} for bad {@code days}, {@code closedDays} or {@code uf}, {@code UNSUPPORTED}
   * for a UF whose holidays are on hold, {@code OUT_OF_RANGE} past 9999-12-31.
   */
  public static String getCivilDueDate(
      @Nullable String date, long days, @Nullable List<String> closedDays) {
    return getCivilDueDate(date, days, closedDays, null);
  }

  /** As {@link #getCivilDueDate(String, long, List)}, with the options given. */
  public static String getCivilDueDate(
      @Nullable String date,
      long days,
      @Nullable List<String> closedDays,
      @Nullable GetCivilDueDateOptions options) {
    String fn = "legalDeadline.getCivilDueDate";
    GetCivilDueDateOptions o = options == null ? GetCivilDueDateOptions.builder().build() : options;
    BusinessDays calendar = courtCalendar(fn, o.uf, o.federalCourt);
    Set<Long> closed = closedDayNumbers(fn, days, closedDays);
    long start = startDay(fn, date);
    LongPredicate open =
        day -> outsideRecess(day) && calendar.isBusiness(day) && !closed.contains(day);
    return IsoDate.isoDate(nth(fn, start, days, open));
  }

  /**
   * The due day of a deadline in calendar days, under the CPP (legalDeadline.R10, R11). It starts
   * on the first day with court hours after {@code date}, and a due day without court hours moves
   * to the next one that has them. 20 December to 20 January suspends the count (legalDeadline.R8).
   * {@code closedDays} and the errors are those of {@link #getCivilDueDate(String, long, List)}.
   */
  public static String getCriminalDueDate(
      @Nullable String date, long days, @Nullable List<String> closedDays) {
    return getCriminalDueDate(date, days, closedDays, null);
  }

  /** As {@link #getCriminalDueDate(String, long, List)}, with the options given. */
  public static String getCriminalDueDate(
      @Nullable String date,
      long days,
      @Nullable List<String> closedDays,
      @Nullable GetCriminalDueDateOptions options) {
    String fn = "legalDeadline.getCriminalDueDate";
    GetCriminalDueDateOptions o =
        options == null ? GetCriminalDueDateOptions.builder().build() : options;
    return criminalDueDate(fn, date, days, closedDays, o.uf, o.federalCourt, true);
  }

  /**
   * The due day of a deadline in calendar days, under CPP art. 798-A, for a defendant in custody,
   * Lei Maria da Penha and urgent measures. It counts like {@link #getCriminalDueDate}, but 20
   * December to 20 January does not suspend it (legalDeadline.R8). {@code closedDays} and the
   * errors are those of {@link #getCivilDueDate(String, long, List)}.
   */
  public static String getUrgentCriminalDueDate(
      @Nullable String date, long days, @Nullable List<String> closedDays) {
    return getUrgentCriminalDueDate(date, days, closedDays, null);
  }

  /** As {@link #getUrgentCriminalDueDate(String, long, List)}, with the options given. */
  public static String getUrgentCriminalDueDate(
      @Nullable String date,
      long days,
      @Nullable List<String> closedDays,
      @Nullable GetUrgentCriminalDueDateOptions options) {
    String fn = "legalDeadline.getUrgentCriminalDueDate";
    GetUrgentCriminalDueDateOptions o =
        options == null ? GetUrgentCriminalDueDateOptions.builder().build() : options;
    return criminalDueDate(fn, date, days, closedDays, o.uf, o.federalCourt, false);
  }

  /**
   * The CPP count (R10, R11) of both criminal functions. {@code recess} is whether R8 suspends it.
   */
  private static String criminalDueDate(
      String fn,
      @Nullable String date,
      long days,
      @Nullable List<String> closedDays,
      Optional<String> uf,
      boolean federalCourt,
      boolean recess) {
    BusinessDays calendar = courtCalendar(fn, uf, federalCourt);
    Set<Long> closed = closedDayNumbers(fn, days, closedDays);
    long start = startDay(fn, date);
    LongPredicate counts = day -> !recess || outsideRecess(day);
    LongPredicate open =
        day -> counts.test(day) && calendar.isBusiness(day) && !closed.contains(day);
    long last = nth(fn, nth(fn, start, 1, open), days - 1, counts);
    return IsoDate.isoDate(nth(fn, last - 1, 1, open));
  }

  /**
   * The due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative
   * procedure (legalDeadline.R12). Nothing suspends it, and a due day that is not a business day
   * moves to the next one. {@code closedDays} and the errors are those of {@link
   * #getCivilDueDate(String, long, List)}.
   */
  public static String getAdministrativeDueDate(
      @Nullable String date, long days, @Nullable List<String> closedDays) {
    return getAdministrativeDueDate(date, days, closedDays, null);
  }

  /** As {@link #getAdministrativeDueDate(String, long, List)}, with the options given. */
  public static String getAdministrativeDueDate(
      @Nullable String date,
      long days,
      @Nullable List<String> closedDays,
      @Nullable GetAdministrativeDueDateOptions options) {
    String fn = "legalDeadline.getAdministrativeDueDate";
    GetAdministrativeDueDateOptions o =
        options == null ? GetAdministrativeDueDateOptions.builder().build() : options;
    BusinessDays calendar = new BusinessDays(Holidays.rowsFor(fn, o.uf, "legalDeadline.R9"));
    Set<Long> closed = closedDayNumbers(fn, days, closedDays);
    long start = startDay(fn, date);
    long last = nth(fn, start, days, day -> true);
    return IsoDate.isoDate(
        nth(fn, last - 1, 1, day -> calendar.isBusiness(day) && !closed.contains(day)));
  }

  /** The court business days of the options (R5, R6, R9), before {@code closedDays}. */
  private static BusinessDays courtCalendar(String fn, Optional<String> uf, boolean federal) {
    return new BusinessDays(
        Holidays.rowsFor(fn, uf, "legalDeadline.R9"), year -> courtHolidays(year, federal));
  }

  /**
   * The days that close every court (R5) and, with {@code federal}, the federal and superior courts
   * (R6).
   */
  private static Set<Long> courtHolidays(int year, boolean federal) {
    long sunday = Holidays.easter(year);
    Set<Long> days = new HashSet<>();
    days.add(sunday - 47);
    days.add(Holidays.dayIn(year, 12, 8));
    if (federal) {
      days.add(sunday - 48);
      days.add(Holidays.dayIn(year, 8, 11));
      days.add(Holidays.dayIn(year, 11, 1));
      days.add(Holidays.dayIn(year, 11, 2));
      for (long n = 0; n <= 4; n++) {
        days.add(sunday - n);
      }
      for (int d = 1; d <= 6; d++) {
        days.add(Holidays.dayIn(year, 1, d));
      }
      for (int d = 20; d <= 31; d++) {
        days.add(Holidays.dayIn(year, 12, d));
      }
    }
    return days;
  }

  /** Whether a day is outside 20 December to 20 January (R8). */
  private static boolean outsideRecess(long day) {
    String monthDay = IsoDate.isoDate(day).substring(5);
    return "01-20".compareTo(monthDay) < 0 && "12-20".compareTo(monthDay) > 0;
  }

  /**
   * Checks the count, then the closed days (C-SIG-12), and gives the closed days as day numbers.
   * The list is only read.
   */
  private static Set<Long> closedDayNumbers(
      String fn, long days, @Nullable List<String> closedDays) {
    if (days < 1) {
      throw BrasilInterfaceException.badArgument(
          fn, "days", "legalDeadline.R2", fn + ": days must be a whole number, 1 or more");
    }
    if (closedDays == null) {
      throw BrasilInterfaceException.badArgument(
          fn, "closedDays", "legalDeadline.R3", fn + ": closedDays must be a list of dates");
    }
    Set<Long> closed = new HashSet<>();
    for (String day : closedDays) {
      OptionalLong parsed = IsoDate.parseDay(day);
      if (parsed.isEmpty()) {
        throw BrasilInterfaceException.badArgument(
            fn, "closedDays", "legalDeadline.R3", fn + ": closedDays must be a list of dates");
      }
      closed.add(parsed.getAsLong());
    }
    return closed;
  }

  /** The start day {@code date}, or {@code INVALID_INPUT} when it is not a real day (R1). */
  private static long startDay(String fn, @Nullable String date) {
    return IsoDate.parseDay(date)
        .orElseThrow(
            () ->
                new BrasilInterfaceException(
                    ErrorKind.INVALID_INPUT,
                    fn,
                    "legalDeadline.R1",
                    fn + ": the date is not a real day"));
  }

  /**
   * The n-th day after {@code from} that counts, or {@code from} when n is 0. It fails at once with
   * {@code OUT_OF_RANGE} (R14) when more days are needed than are left up to 9999-12-31, so a huge
   * n never walks.
   */
  private static long nth(String fn, long from, long n, LongPredicate counts) {
    long day = from;
    long left = n;
    while (left > 0) {
      day++;
      if (left > IsoDate.LAST - day + 1) {
        throw new BrasilInterfaceException(
            ErrorKind.OUT_OF_RANGE,
            fn,
            "legalDeadline.R14",
            fn + ": the due day is after 9999-12-31");
      }
      if (counts.test(day)) {
        left--;
      }
    }
    return day;
  }
}
