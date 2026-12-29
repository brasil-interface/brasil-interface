package br.com.brasilinterface;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.IntFunction;

/**
 * The business days of one scope (date.R17). Each year's holidays are read once per call, when the
 * walk first reaches that year (DEC-261).
 */
final class BusinessDays {
  private final List<Holidays.HolidayRow> rows;
  private final IntFunction<Set<Long>> extra;
  private final Map<Integer, Set<Long>> holidays = new HashMap<>();

  BusinessDays(List<Holidays.HolidayRow> rows) {
    this(rows, year -> Set.of());
  }

  /** As {@link #BusinessDays(List)}, with the days that {@code extra} gives for a year too. */
  BusinessDays(List<Holidays.HolidayRow> rows, IntFunction<Set<Long>> extra) {
    this.rows = rows;
    this.extra = extra;
  }

  /** Monday to Friday, and not a holiday of the scope. */
  boolean isBusiness(long day) {
    LocalDate date = LocalDate.ofEpochDay(day);
    DayOfWeek weekday = date.getDayOfWeek();
    if (weekday == DayOfWeek.SATURDAY || weekday == DayOfWeek.SUNDAY) {
      return false;
    }
    return !holidays.computeIfAbsent(date.getYear(), this::holidaysOf).contains(day);
  }

  private Set<Long> holidaysOf(int year) {
    Set<Long> days = new HashSet<>(extra.apply(year));
    rows.forEach(row -> Holidays.dayOf(row, year).ifPresent(days::add));
    return days;
  }
}
