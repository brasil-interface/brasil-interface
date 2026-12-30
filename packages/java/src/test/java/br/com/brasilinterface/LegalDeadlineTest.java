package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Arrays;
import java.util.List;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class LegalDeadlineTest {
  /** One of the three functions, with its options built from a UF (null for none). */
  private interface Due {
    String apply(
        @Nullable String date, long days, @Nullable List<String> closed, @Nullable String uf);
  }

  private static final List<Due> ALL =
      List.of(
          (date, days, closed, uf) ->
              LegalDeadline.getCivilDueDate(
                  date,
                  days,
                  closed,
                  LegalDeadline.GetCivilDueDateOptions.builder().uf(uf).build()),
          (date, days, closed, uf) ->
              LegalDeadline.getCriminalDueDate(
                  date,
                  days,
                  closed,
                  LegalDeadline.GetCriminalDueDateOptions.builder().uf(uf).build()),
          (date, days, closed, uf) ->
              LegalDeadline.getUrgentCriminalDueDate(
                  date,
                  days,
                  closed,
                  LegalDeadline.GetUrgentCriminalDueDateOptions.builder().uf(uf).build()),
          (date, days, closed, uf) ->
              LegalDeadline.getAdministrativeDueDate(
                  date,
                  days,
                  closed,
                  LegalDeadline.GetAdministrativeDueDateOptions.builder().uf(uf).build()));

  @Test
  void countsCourtBusinessDaysInCivilDeadline() {
    assertEquals("2026-03-23", LegalDeadline.getCivilDueDate("2026-03-02", 15, List.of()));
    assertEquals(
        "2026-03-24",
        LegalDeadline.getCivilDueDate("2026-03-02", 15, List.of("2026-03-19", "2026-03-19")));
    assertEquals(
        "2026-07-10",
        LegalDeadline.getCivilDueDate(
            "2026-07-08",
            1,
            List.of(),
            LegalDeadline.GetCivilDueDateOptions.builder().uf("SP").build()));
  }

  @Test
  void nullOptionsMeanTheDefaults() {
    assertEquals("2026-03-23", LegalDeadline.getCivilDueDate("2026-03-02", 15, List.of(), null));
    assertEquals("2026-01-23", LegalDeadline.getCriminalDueDate("2025-12-17", 5, List.of(), null));
    assertEquals(
        "2026-03-16", LegalDeadline.getAdministrativeDueDate("2026-03-06", 10, List.of(), null));
  }

  @Test
  void suspendsTheCountFrom20DecemberTo20January() {
    assertEquals("2026-01-27", LegalDeadline.getCivilDueDate("2025-12-19", 5, List.of()));
    assertEquals("2026-01-23", LegalDeadline.getCriminalDueDate("2025-12-17", 5, List.of()));
    assertEquals("2025-12-22", LegalDeadline.getUrgentCriminalDueDate("2025-12-17", 5, List.of()));
  }

  @Test
  void addsTheHolidaysOfTheFederalCourts() {
    // Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
    var plain = LegalDeadline.GetUrgentCriminalDueDateOptions.builder().build();
    var federal =
        LegalDeadline.GetUrgentCriminalDueDateOptions.builder().federalCourt(true).build();
    String[][] cases = {
      {"2026-02-13", "2026-02-16", "2026-02-18"},
      {"2026-03-31", "2026-04-01", "2026-04-06"},
      {"2026-08-10", "2026-08-11", "2026-08-12"},
      {"2027-10-29", "2027-11-01", "2027-11-03"},
      {"2026-12-18", "2026-12-21", "2027-01-07"},
    };
    for (String[] c : cases) {
      assertEquals(c[1], LegalDeadline.getUrgentCriminalDueDate(c[0], 1, List.of(), plain));
      assertEquals(c[2], LegalDeadline.getUrgentCriminalDueDate(c[0], 1, List.of(), federal));
    }
  }

  @Test
  void movesCriminalOrAdministrativeDueDayThatIsNotBusinessDay() {
    assertEquals("2026-03-09", LegalDeadline.getCriminalDueDate("2026-03-05", 3, List.of()));
    assertEquals(
        "2026-03-11", LegalDeadline.getCriminalDueDate("2026-03-05", 3, List.of("2026-03-06")));
    assertEquals("2026-04-22", LegalDeadline.getAdministrativeDueDate("2026-04-11", 10, List.of()));
    assertEquals(
        "2026-03-13",
        LegalDeadline.getAdministrativeDueDate("2026-03-02", 10, List.of("2026-03-12")));
  }

  @Test
  void checksTheOptionsDaysClosedDaysAndDateInThatOrder() {
    for (Due due : ALL) {
      assertFails(() -> due.apply("x", 0, null, "XX"), ErrorKind.INVALID_ARGUMENT, "C-NORM-9");
      assertFails(
          () -> due.apply("x", 1, List.of(), "ES"), ErrorKind.UNSUPPORTED, "legalDeadline.R9");
      for (long days : new long[] {0, -1}) {
        assertFails(
            () -> due.apply("x", days, null, null), ErrorKind.INVALID_ARGUMENT, "legalDeadline.R2");
      }
      // A hole in a list is no date, and a list that is not there is none either.
      for (List<String> closed :
          Arrays.asList(
              null,
              List.of("2026-02-30"),
              Arrays.asList("2026-03-02", null),
              Arrays.asList((String) null))) {
        assertFails(
            () -> due.apply("x", 1, closed, null), ErrorKind.INVALID_ARGUMENT, "legalDeadline.R3");
      }
      assertFails(
          () -> due.apply("2026-02-30", 1, null, null),
          ErrorKind.INVALID_ARGUMENT,
          "legalDeadline.R3");
      assertFails(
          () -> due.apply("2026-02-30", 1, List.of(), null),
          ErrorKind.INVALID_INPUT,
          "legalDeadline.R1");
      assertFails(
          () -> due.apply(null, 1, List.of(), null), ErrorKind.INVALID_INPUT, "legalDeadline.R1");
    }
  }

  @Test
  void refusesDueDayAfter9999AtOnceForHugeCount() {
    for (Due due : ALL) {
      for (long days : new long[] {1, Long.MAX_VALUE}) {
        assertFails(
            () -> due.apply("9999-12-31", days, List.of(), null),
            ErrorKind.OUT_OF_RANGE,
            "legalDeadline.R14");
      }
    }
    assertEquals("9999-12-31", LegalDeadline.getAdministrativeDueDate("9999-12-30", 1, List.of()));
  }

  @Test
  void urgentErrorsNameTheUrgentFunction() {
    BrasilInterfaceException e =
        assertThrows(
            BrasilInterfaceException.class,
            () -> LegalDeadline.getUrgentCriminalDueDate("2026-03-02", 0, List.of()));
    assertEquals("legalDeadline.getUrgentCriminalDueDate", e.getFunction());
  }

  private static void assertFails(Executable call, ErrorKind kind, String rule) {
    BrasilInterfaceException e = assertThrows(BrasilInterfaceException.class, call);
    assertEquals(kind, e.getKind());
    assertEquals(rule, e.getRule());
  }
}
