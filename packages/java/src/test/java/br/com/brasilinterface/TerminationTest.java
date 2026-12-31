package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Optional;
import java.util.function.Function;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class TerminationTest {
  @Test
  void dismissalWithoutCauseIndemnified() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-01-15",
                "2026-06-15",
                "dismissal_without_cause",
                "indemnified",
                Optional.empty(),
                Optional.of("7200.00")));
    assertEquals(
        new Termination.TerminationResult(
            "1500.00", 36, "3600.00", "1750.00", "1500.00", "500.00", "0.00", "0.00", "8850.00",
            "2880.00"),
        result);
  }

  @Test
  void mutualAgreementIndemnified() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-01-15",
                "2026-06-15",
                "mutual_agreement",
                "indemnified",
                Optional.empty(),
                Optional.of("7200.00")));
    assertEquals(
        new Termination.TerminationResult(
            "1500.00", 36, "1800.00", "1750.00", "1500.00", "500.00", "0.00", "0.00", "7050.00",
            "1440.00"),
        result);
  }

  @Test
  void resignationWorkedAndRoundingHalfUp() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-01-15",
                "2026-06-15",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.of("7200.00")));
    assertEquals(
        new Termination.TerminationResult(
            "1500.00", 30, "0.00", "1500.00", "1250.00", "416.67", "0.00", "0.00", "4666.67",
            "0.00"),
        result);
  }

  @Test
  void dismissalForCauseWaived() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-01-15",
                "2026-06-15",
                "dismissal_for_cause",
                "waived",
                Optional.empty(),
                Optional.of("7200.00")));
    assertEquals(
        new Termination.TerminationResult(
            "1500.00", 0, "0.00", "0.00", "0.00", "0.00", "0.00", "0.00", "1500.00", "0.00"),
        result);
  }

  @Test
  void capsNoticeAt90AndSalaryBalanceAt30AndHandlesExpiredVacation() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000",
                "2000-01-10",
                "2026-01-31",
                "dismissal_without_cause",
                "worked",
                Optional.of(2L),
                Optional.empty()));
    assertEquals("3000.00", result.salaryBalance());
    assertEquals(90, result.noticeDays());
    assertEquals("0.00", result.noticePay());
    assertEquals("250.00", result.thirteenthProportional());
    assertEquals("250.00", result.proportionalVacation());
    assertEquals("83.33", result.proportionalVacationThird());
    assertEquals("6000.00", result.expiredVacation());
    assertEquals("2000.00", result.expiredVacationThird());
    assertEquals("11583.33", result.totalGross());
    assertEquals("0.00", result.fgtsFine());
  }

  @Test
  void handlesSameYearAdmissionShortMonthsAndSingleDecimal() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "2400.5",
                "2026-06-20",
                "2026-07-10",
                "resignation",
                "indemnified",
                Optional.of(0L),
                Optional.of("100.5")));
    // June has 11 days (< 15), July has 10 days (< 15) -> 0 avos 13th.
    // Vacation: 20 days total >= 15 -> 1 avo.
    assertEquals("800.17", result.salaryBalance());
    assertEquals(30, result.noticeDays());
    assertEquals("0.00", result.noticePay());
    assertEquals("0.00", result.thirteenthProportional());
    assertEquals("200.04", result.proportionalVacation());
    assertEquals("66.68", result.proportionalVacationThird());
    assertEquals("0.00", result.fgtsFine());
  }

  @Test
  void handlesCompletedYearsComparisonAndMutualAgreementWorked() {
    Termination.TerminationResult beforeMonth =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-08-20",
                "2026-06-10",
                "mutual_agreement",
                "worked",
                Optional.empty(),
                Optional.of("500.00")));
    assertEquals(33, beforeMonth.noticeDays());
    assertEquals("0.00", beforeMonth.noticePay());
    assertEquals("100.00", beforeMonth.fgtsFine());

    Termination.TerminationResult sameMonthBeforeDay =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-06-20",
                "2026-06-10",
                "dismissal_without_cause",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals(33, sameMonthBeforeDay.noticeDays());
    assertEquals("3000.00", sameMonthBeforeDay.proportionalVacation());
  }

  @Test
  void handlesDismissalForCauseIndemnifiedAndLeapDayAdmission() {
    Termination.TerminationResult causeIndemnified =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-02-29",
                "2026-02-28",
                "dismissal_for_cause",
                "indemnified",
                Optional.empty(),
                Optional.empty()));
    assertEquals(0, causeIndemnified.noticeDays());
    assertEquals("0.00", causeIndemnified.noticePay());

    Termination.TerminationResult leapResignation =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-02-29",
                "2026-02-28",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("3000.00", leapResignation.proportionalVacation());
  }

  @Test
  void roundsExactHalfUp() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "0.03",
                "2026-01-01",
                "2026-01-15",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("0.02", result.salaryBalance());
  }

  @Test
  void countsInclusiveDaysForSameMonthAndVacationFraction() {
    Termination.TerminationResult fourteenDays =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2026-06-10",
                "2026-06-23",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("1400.00", fourteenDays.salaryBalance());
    assertEquals("0.00", fourteenDays.thirteenthProportional());
    assertEquals("0.00", fourteenDays.proportionalVacation());

    Termination.TerminationResult fifteenDays =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2026-06-10",
                "2026-06-24",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("1500.00", fifteenDays.salaryBalance());
    assertEquals("250.00", fifteenDays.thirteenthProportional());
    assertEquals("250.00", fifteenDays.proportionalVacation());

    Termination.TerminationResult cappedMonth =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2026-01-01",
                "2026-01-31",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("3000.00", cappedMonth.salaryBalance());

    Termination.TerminationResult priorYearSameMonth =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2025-06-10",
                "2026-06-15",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("1500.00", priorYearSameMonth.salaryBalance());

    Termination.TerminationResult fullFebSameMonth =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2025-02-01",
                "2025-02-28",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("3000.00", fullFebSameMonth.salaryBalance());

    Termination.TerminationResult partialFebSameMonth =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2025-02-10",
                "2025-02-28",
                "resignation",
                "worked",
                Optional.empty(),
                Optional.empty()));
    assertEquals("1900.00", partialFebSameMonth.salaryBalance());
  }

  @Test
  void projectsNoticeAcrossYearAndAnniversaryBoundaries() {
    Termination.TerminationResult result =
        Termination.calculate(
            new Termination.TerminationInput(
                "3000.00",
                "2024-01-15",
                "2025-12-20",
                "dismissal_without_cause",
                "indemnified",
                Optional.empty(),
                Optional.empty()));
    // 1 completed year at term -> 33 notice days -> effEnd = 2026-01-22 (crosses year + anniv).
    // 13th: 12 months of 2025 + 22 days of Jan 2026 -> 13 avos = 3250.00.
    // Vacation: (2 - 1) * 12 + 0 + (8 < 15 ? 0 : 1) -> 12 avos = 3000.00.
    assertEquals(33, result.noticeDays());
    assertEquals("3250.00", result.thirteenthProportional());
    assertEquals("3000.00", result.proportionalVacation());
    assertEquals("1000.00", result.proportionalVacationThird());
  }

  @Test
  void rejectsInvalidInputsWithRuleAndField() throws ReflectiveOperationException {
    Function<Termination.TerminationInput, Termination.TerminationResult> calc =
        Termination::calculate;
    assertError(() -> calc.apply(null), "fields", "termination.R1");
    assertError(inputWith(0, null), "grossSalary", "termination.R1");
    assertError(inputWith(0, "-10.00"), "grossSalary", "termination.R1");
    assertError(inputWith(0, "10.123"), "grossSalary", "termination.R1");
    assertError(inputWith(1, null), "admissionDate", "termination.R1");
    assertError(inputWith(1, "2024/01/01"), "admissionDate", "termination.R1");
    assertError(inputWith(1, "0000-01-01"), "admissionDate", "termination.R1");
    assertError(inputWith(1, "2025-02-29"), "admissionDate", "termination.R1");
    assertError(inputWith(2, "2024-01-14"), "terminationDate", "termination.R1");
    assertError(inputWith(3, null), "terminationType", "termination.R2");
    assertError(inputWith(3, "fired"), "terminationType", "termination.R2");
    assertError(inputWith(4, null), "noticeMode", "termination.R2");
    assertError(inputWith(4, "other"), "noticeMode", "termination.R2");
    assertError(inputWith(5, null), "expiredVacationPeriods", "termination.R1");
    assertError(inputWith(5, Optional.of(-1L)), "expiredVacationPeriods", "termination.R1");
    assertError(inputWith(6, null), "fgtsBalance", "termination.R1");
    assertError(inputWith(6, Optional.of("bad")), "fgtsBalance", "termination.R1");
  }

  /** A TerminationInput overriding one component, null ones included. */
  private static Termination.TerminationInput inputWith(int index, @Nullable Object value)
      throws ReflectiveOperationException {
    @Nullable Object[] parts = {
      "3000.00",
      "2024-01-15",
      "2026-06-15",
      "resignation",
      "worked",
      Optional.empty(),
      Optional.empty()
    };
    parts[index] = value;
    return (Termination.TerminationInput)
        Termination.TerminationInput.class.getDeclaredConstructors()[0].newInstance(parts);
  }

  private static void assertError(Termination.TerminationInput input, String field, String rule) {
    assertError(() -> Termination.calculate(input), field, rule);
  }

  private static void assertError(Executable call, String field, String rule) {
    BrasilInterfaceException err = assertThrows(BrasilInterfaceException.class, call);
    assertEquals(ErrorKind.INVALID_ARGUMENT, err.getKind());
    assertEquals("termination.calculate", err.getFunction());
    assertEquals(rule, err.getRule());
    assertEquals(field, err.getField().orElseThrow());
  }
}
