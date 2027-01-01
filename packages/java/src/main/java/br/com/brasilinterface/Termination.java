package br.com.brasilinterface;

import java.math.BigInteger;
import java.time.DateTimeException;
import java.time.LocalDate;
import java.util.Locale;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * Itemized CLT termination pay calculation aid for four settled contract endings (not legal
 * advice). Covers rules {@code termination.R1} to {@code termination.R7}.
 */
public final class Termination {
  private static final String FN = "termination.calculate";
  private static final String RULE_R1 = "termination.R1";
  private static final String RULE_R2 = "termination.R2";
  private static final String DISMISSAL_WITHOUT_CAUSE = "dismissal_without_cause";
  private static final String DISMISSAL_FOR_CAUSE = "dismissal_for_cause";
  private static final String RESIGNATION = "resignation";
  private static final String MUTUAL_AGREEMENT = "mutual_agreement";
  private static final String INDEMNIFIED = "indemnified";

  private static final Pattern DECIMAL_RE =
      Pattern.compile("(?:0|[1-9][0-9]{0,14})(?:\\.[0-9]{1,2})?");
  private static final Pattern DATE_RE = Pattern.compile("[0-9]{4}-[0-9]{2}-[0-9]{2}");

  private static final Set<String> TERMINATION_TYPES =
      Set.of(DISMISSAL_WITHOUT_CAUSE, DISMISSAL_FOR_CAUSE, RESIGNATION, MUTUAL_AGREEMENT);
  private static final Set<String> NOTICE_MODES = Set.of("worked", INDEMNIFIED, "waived");

  private static final BigInteger TWO = BigInteger.valueOf(2);
  private static final BigInteger THREE = BigInteger.valueOf(3);
  private static final BigInteger TWELVE = BigInteger.valueOf(12);
  private static final BigInteger TWENTY = BigInteger.valueOf(20);
  private static final BigInteger THIRTY = BigInteger.valueOf(30);
  private static final BigInteger FORTY = BigInteger.valueOf(40);
  private static final BigInteger SIXTY = BigInteger.valueOf(60);
  private static final BigInteger HUNDRED = BigInteger.valueOf(100);

  private Termination() {}

  /** Input fields for {@link #calculate(TerminationInput)} (termination.R1, R2). */
  public record TerminationInput(
      String grossSalary,
      String admissionDate,
      String terminationDate,
      String terminationType,
      String noticeMode,
      Optional<Long> expiredVacationPeriods,
      Optional<String> fgtsBalance) {}

  /** Itemized result of {@link #calculate(TerminationInput)} (calculation aid only). */
  public record TerminationResult(
      String salaryBalance,
      int noticeDays,
      String noticePay,
      String thirteenthProportional,
      String proportionalVacation,
      String proportionalVacationThird,
      String expiredVacation,
      String expiredVacationThird,
      String totalGross,
      String fgtsFine) {}

  /**
   * Computes itemized CLT termination pay components (calculation aid only, not legal advice).
   * Follows rules {@code termination.R1} to {@code termination.R7}.
   */
  public static TerminationResult calculate(TerminationInput fields) {
    if (fields == null) {
      throw badArgument("fields", RULE_R1, "fields must be a record");
    }
    final BigInteger gross = parseCents("grossSalary", fields.grossSalary());
    LocalDate adm = parseDate("admissionDate", fields.admissionDate());
    LocalDate term = parseDate("terminationDate", fields.terminationDate());
    if (term.isBefore(adm)) {
      throw badArgument(
          "terminationDate", RULE_R1, "terminationDate must be on or after admissionDate");
    }

    String ttype = fields.terminationType();
    if (ttype == null || !TERMINATION_TYPES.contains(ttype)) {
      throw badArgument("terminationType", RULE_R2, "invalid terminationType");
    }
    String noticeMode = fields.noticeMode();
    if (noticeMode == null || !NOTICE_MODES.contains(noticeMode)) {
      throw badArgument("noticeMode", RULE_R2, "invalid noticeMode");
    }

    final BigInteger expVacPeriods = parseExpiredPeriods(fields.expiredVacationPeriods());
    final BigInteger fgtsBalance = parseOptionalCents("fgtsBalance", fields.fgtsBalance());

    boolean sameMonth =
        adm.getYear() == term.getYear() && adm.getMonthValue() == term.getMonthValue();
    int daysWorked;
    if (term.getDayOfMonth() == term.lengthOfMonth() && (!sameMonth || adm.getDayOfMonth() == 1)) {
      daysWorked = 30;
    } else if (sameMonth) {
      daysWorked = Math.min(term.getDayOfMonth() - adm.getDayOfMonth() + 1, 30);
    } else {
      daysWorked = Math.min(term.getDayOfMonth(), 30);
    }
    BigInteger salaryBalance = divHalfUp(gross.multiply(BigInteger.valueOf(daysWorked)), THIRTY);

    int noticeDays = computeNoticeDays(ttype, completedYears(adm, term));
    BigInteger noticePay = BigInteger.ZERO;
    LocalDate effEnd = term;
    if (INDEMNIFIED.equals(noticeMode) && DISMISSAL_WITHOUT_CAUSE.equals(ttype)) {
      noticePay = divHalfUp(gross.multiply(BigInteger.valueOf(noticeDays)), THIRTY);
      effEnd = term.plusDays(noticeDays);
    } else if (INDEMNIFIED.equals(noticeMode) && MUTUAL_AGREEMENT.equals(ttype)) {
      noticePay = divHalfUp(gross.multiply(BigInteger.valueOf(noticeDays)), SIXTY);
      effEnd = term.plusDays(noticeDays);
    }

    BigInteger thirteenth = BigInteger.ZERO;
    BigInteger propVac = BigInteger.ZERO;
    if (!DISMISSAL_FOR_CAUSE.equals(ttype)) {
      thirteenth =
          divHalfUp(gross.multiply(BigInteger.valueOf(avosThirteenth(adm, term, effEnd))), TWELVE);
      propVac =
          divHalfUp(gross.multiply(BigInteger.valueOf(avosVacation(adm, term, effEnd))), TWELVE);
    }

    BigInteger propVacThird = divHalfUp(propVac, THREE);
    BigInteger expVac = gross.multiply(expVacPeriods);
    BigInteger expVacThird = divHalfUp(expVac, THREE);
    BigInteger totalGross =
        salaryBalance
            .add(noticePay)
            .add(thirteenth)
            .add(propVac)
            .add(propVacThird)
            .add(expVac)
            .add(expVacThird);

    BigInteger fgtsFine = computeFgtsFine(ttype, fgtsBalance);

    return new TerminationResult(
        formatCents(salaryBalance),
        noticeDays,
        formatCents(noticePay),
        formatCents(thirteenth),
        formatCents(propVac),
        formatCents(propVacThird),
        formatCents(expVac),
        formatCents(expVacThird),
        formatCents(totalGross),
        formatCents(fgtsFine));
  }

  private static int computeNoticeDays(String ttype, int years) {
    if (DISMISSAL_WITHOUT_CAUSE.equals(ttype) || MUTUAL_AGREEMENT.equals(ttype)) {
      return Math.min(90, 30 + 3 * years);
    }
    if (RESIGNATION.equals(ttype)) {
      return 30;
    }
    return 0;
  }

  private static BigInteger computeFgtsFine(String ttype, BigInteger fgtsBalance) {
    if (DISMISSAL_WITHOUT_CAUSE.equals(ttype)) {
      return divHalfUp(fgtsBalance.multiply(FORTY), HUNDRED);
    }
    if (MUTUAL_AGREEMENT.equals(ttype)) {
      return divHalfUp(fgtsBalance.multiply(TWENTY), HUNDRED);
    }
    return BigInteger.ZERO;
  }

  private static int completedYears(LocalDate adm, LocalDate end) {
    int years = end.getYear() - adm.getYear();
    if (end.getMonthValue() < adm.getMonthValue()
        || (end.getMonthValue() == adm.getMonthValue()
            && end.getDayOfMonth() < adm.getDayOfMonth())) {
      years--;
    }
    return Math.max(years, 0);
  }

  private static int avosThirteenth(LocalDate adm, LocalDate term, LocalDate effEnd) {
    LocalDate jan1 = LocalDate.of(term.getYear(), 1, 1);
    LocalDate start = adm.isAfter(jan1) ? adm : jan1;
    int avos = 0;
    int startIndex = start.getYear() * 12 + start.getMonthValue();
    int endIndex = effEnd.getYear() * 12 + effEnd.getMonthValue();
    for (int index = startIndex; index <= endIndex; index++) {
      int year = (index - 1) / 12;
      int month = (index - 1) % 12 + 1;
      LocalDate monthStart = index == startIndex ? start : LocalDate.of(year, month, 1);
      LocalDate monthEnd =
          index == endIndex ? effEnd : LocalDate.of(year, month, monthStart.lengthOfMonth());
      if (monthEnd.toEpochDay() - monthStart.toEpochDay() + 1 >= 15) {
        avos++;
      }
    }
    return avos;
  }

  private static int avosVacation(LocalDate adm, LocalDate term, LocalDate effEnd) {
    int months =
        (effEnd.getYear() - adm.getYear()) * 12 + effEnd.getMonthValue() - adm.getMonthValue();
    if (effEnd.getDayOfMonth() < adm.getDayOfMonth()) {
      months--;
    }
    // A month of service starts on the day of the admission, or on the 1st of the next month when
    // its month lacks that day (termination.R6).
    LocalDate first = adm.withDayOfMonth(1).plusMonths(months);
    LocalDate start = first.plusDays(Math.min(adm.getDayOfMonth() - 1, first.lengthOfMonth()));
    int fraction = effEnd.toEpochDay() - start.toEpochDay() + 1 >= 15 ? 1 : 0;
    return months + fraction - completedYears(adm, term) * 12;
  }

  private static BigInteger parseExpiredPeriods(Optional<Long> value) {
    if (value == null) {
      throw badArgument("expiredVacationPeriods", RULE_R1, "expiredVacationPeriods is required");
    }
    long periods = value.orElse(0L);
    if (periods < 0) {
      throw badArgument(
          "expiredVacationPeriods",
          RULE_R1,
          "expiredVacationPeriods must be a non-negative integer");
    }
    return BigInteger.valueOf(periods);
  }

  private static BigInteger parseOptionalCents(String field, Optional<String> value) {
    if (value == null) {
      throw badArgument(field, RULE_R1, field + " is required");
    }
    if (value.isEmpty()) {
      return BigInteger.ZERO;
    }
    return parseCents(field, value.get());
  }

  private static LocalDate parseDate(String field, @Nullable String value) {
    if (value == null || !DATE_RE.matcher(value).matches()) {
      throw badArgument(field, RULE_R1, field + " must be an ISO date YYYY-MM-DD");
    }
    int year = Integer.parseInt(value.substring(0, 4));
    int month = Integer.parseInt(value.substring(5, 7));
    int day = Integer.parseInt(value.substring(8, 10));
    if (year < 1) {
      throw badArgument(field, RULE_R1, field + " is not a valid calendar date");
    }
    try {
      return LocalDate.of(year, month, day);
    } catch (DateTimeException e) {
      BrasilInterfaceException error =
          badArgument(field, RULE_R1, field + " is not a valid calendar date");
      error.initCause(e);
      throw error;
    }
  }

  private static BigInteger parseCents(String field, @Nullable String value) {
    if (value == null || !DECIMAL_RE.matcher(value).matches()) {
      throw badArgument(
          field, RULE_R1, field + " must be a non-negative decimal with at most 2 decimal places");
    }
    int dot = value.indexOf('.');
    if (dot < 0) {
      return new BigInteger(value).multiply(HUNDRED);
    }
    String intPart = value.substring(0, dot);
    String fracPart = value.substring(dot + 1);
    String cents = fracPart.length() == 1 ? fracPart + "0" : fracPart;
    return new BigInteger(intPart).multiply(HUNDRED).add(new BigInteger(cents));
  }

  private static String formatCents(BigInteger cents) {
    BigInteger[] divRem = cents.divideAndRemainder(HUNDRED);
    return divRem[0] + "." + String.format(Locale.ROOT, "%02d", divRem[1]);
  }

  private static BigInteger divHalfUp(BigInteger num, BigInteger den) {
    return num.add(den.divide(TWO)).divide(den);
  }

  private static BrasilInterfaceException badArgument(String field, String rule, String message) {
    return BrasilInterfaceException.badArgument(FN, field, rule, message);
  }
}
