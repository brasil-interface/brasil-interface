package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import org.junit.jupiter.api.Test;

class SpedTest {
  @Test
  void acceptsValidEnvelopeWithCrlfAndWithoutTrailingNewline() {
    String sped =
        "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\r\n"
            + "|0001|0|\r\n"
            + "|9900|0000|1|\r\n"
            + "|9900|0001|1|\r\n"
            + "|9900|9900|5|\r\n"
            + "|9900|9990|1|\r\n"
            + "|9900|9999|1|\r\n"
            + "|9990|7|\r\n"
            + "|9999|9|";
    Sped.SpedCheckResult result = Sped.checkStructure(sped);
    assertTrue(result.valid());
    assertEquals(9, result.lineCount());
    assertEquals(List.of(), result.issues());
  }

  @Test
  void rejectsNullAndBlankInputWithSpedR1() {
    for (String value : new String[] {null, "", "   \r\n\t "}) {
      BrasilInterfaceException ex =
          assertThrows(BrasilInterfaceException.class, () -> Sped.checkStructure(value));
      assertEquals(ErrorKind.INVALID_INPUT, ex.getKind());
      assertEquals("sped.checkStructure", ex.getFunction());
      assertEquals("sped.R1", ex.getRule());
    }
  }

  @Test
  void reportsBadFramingBadRegisterAndMissingEnvelope() {
    String sped = "0000|\n|\n|0000\n|ab12|\n";
    Sped.SpedCheckResult result = Sped.checkStructure(sped);
    assertFalse(result.valid());
    assertEquals(4, result.lineCount());
    assertEquals(
        List.of(
            "bad_framing",
            "bad_framing",
            "bad_framing",
            "bad_register",
            "missing_opening",
            "missing_closing"),
        result.issues().stream().map(Sped.SpedIssue::code).toList());
    assertEquals("", result.issues().get(4).register());
    assertEquals("", result.issues().get(5).register());
  }

  @Test
  void reportsMissingOpeningAndClosingWhenValidLinesAreWrongRegisters() {
    String sped = "|0001|0|\n|0001|0|\n";
    Sped.SpedCheckResult result = Sped.checkStructure(sped);
    assertFalse(result.valid());
    assertEquals(
        List.of(
            new Sped.SpedIssue(1, "0001", "missing_opening", "first line must be register 0000"),
            new Sped.SpedIssue(2, "0001", "missing_closing", "last line must be register 9999")),
        result.issues());
  }

  @Test
  void reportsOpeningOnLaterLineAndClosingOnEarlierLine() {
    String sped = "|bad|\n|0000|\n|9999|3|\n|bad|\n";
    Sped.SpedCheckResult result = Sped.checkStructure(sped);
    assertFalse(result.valid());
    assertTrue(result.issues().stream().anyMatch(i -> "missing_opening".equals(i.code())));
    assertTrue(result.issues().stream().anyMatch(i -> "missing_closing".equals(i.code())));
  }

  @Test
  void reportsCountMismatchesFor9900And9990And9999() {
    String sped =
        "|0000|018|0|01062026|30062026|EMPRESA|\n"
            + "|9900|0000|2|\n"
            + "|9900|9999|abc|\n"
            + "|9900|9990|99999999999999999999|\n"
            + "|9900|\n"
            + "|9990|99|\n"
            + "|9999|9|\n";
    Sped.SpedCheckResult result = Sped.checkStructure(sped);
    assertFalse(result.valid());
    assertEquals(
        List.of(
            "register_count_mismatch",
            "register_count_mismatch",
            "register_count_mismatch",
            "register_count_mismatch",
            "block9_count_mismatch",
            "line_count_mismatch",
            "missing_register_count"),
        result.issues().stream().map(Sped.SpedIssue::code).toList());
    assertEquals(
        "register 0000 count mismatch: declared 2, actual 1", result.issues().get(0).message());
    assertEquals(
        "register 9999 count mismatch: declared abc, actual 1", result.issues().get(1).message());
    assertEquals(
        "register 9990 count mismatch: declared 99999999999999999999, actual 1",
        result.issues().get(2).message());
    assertEquals("register  count mismatch: declared , actual 0", result.issues().get(3).message());
    assertEquals("block 9 count mismatch: declared 99, actual 6", result.issues().get(4).message());
    assertEquals("line count mismatch: declared 9, actual 7", result.issues().get(5).message());
    assertEquals("missing 9900 count for register 9900", result.issues().get(6).message());
    assertEquals(0, result.issues().get(6).line());
    assertEquals("9900", result.issues().get(6).register());
  }

  @Test
  void validatesCalendarDatesAndLeapYearsInRegister0000() {
    // Leap years (2024, 2000) and non-leap years (2025, 1900), plus 30-day months.
    assertTrue(Sped.checkStructure("|0000|018|0|29022024|30042024|\n|9999|2|\n").valid());
    assertTrue(Sped.checkStructure("|0000|018|0|29022000|30062000|\n|9999|2|\n").valid());
    assertTrue(Sped.checkStructure("|0000|018|0|30092025|30112025|\n|9999|2|\n").valid());
    assertTrue(Sped.checkStructure("|0000|018|0|01062026|notadate|\n|9999|2|\n").valid());
    assertTrue(Sped.checkStructure("|0000|018|0|notadate|30062026|\n|9999|2|\n").valid());
    assertTrue(Sped.checkStructure("|0000|\n|9999|2|\n").valid());

    // Invalid dates and reversed range.
    List<String> invalid =
        List.of(
            "|0000|018|0|29022025|01032025|\n|9999|2|\n",
            "|0000|018|0|29021900|01031900|\n|9999|2|\n",
            "|0000|018|0|01010000|02010000|\n|9999|2|\n",
            "|0000|018|0|01002026|02012026|\n|9999|2|\n",
            "|0000|018|0|01132026|02122026|\n|9999|2|\n",
            "|0000|018|0|00012026|02012026|\n|9999|2|\n",
            "|0000|018|0|01062026|31062026|\n|9999|2|\n");
    for (String sped : invalid) {
      Sped.SpedCheckResult result = Sped.checkStructure(sped);
      assertFalse(result.valid(), sped);
      assertEquals("invalid_date_range", result.issues().get(0).code(), sped);
      assertEquals("invalid DT_INI or DT_FIN date", result.issues().get(0).message(), sped);
    }

    Sped.SpedCheckResult reversed =
        Sped.checkStructure("|0000|018|0|30062026|01062026|\n|9999|2|\n");
    assertFalse(reversed.valid());
    assertEquals("invalid_date_range", reversed.issues().get(0).code());
    assertEquals("DT_INI is after DT_FIN", reversed.issues().get(0).message());
  }

  @Test
  void handlesShort9990And9999Rows() {
    Sped.SpedCheckResult result = Sped.checkStructure("|0000|\n|9990|\n|9999|\n");
    assertFalse(result.valid());
    assertEquals(
        List.of("block9_count_mismatch", "line_count_mismatch"),
        result.issues().stream().map(Sped.SpedIssue::code).toList());
  }

  @Test
  void checksNonBlock9ClosersAndDuplicateOrMissing9900Counts() {
    String validBlocks =
        "|0000|018|0|01062026|30062026|EMPRESA|\r\n"
            + "|0990|2|\r\n"
            + "|9900|0000|1|\r\n"
            + "|9900|0990|1|\r\n"
            + "|9900|9900|6|\r\n"
            + "|9900|9990|1|\r\n"
            + "|9900|9999|1|\r\n"
            + "|9900|C990|1|\r\n"
            + "|C990|1|\r\n"
            + "|9990|8|\r\n"
            + "|9999|11|\r\n";
    assertTrue(Sped.checkStructure(validBlocks).valid());

    String badBlockAndDupAndMissing =
        "|0000|018|0|01062026|30062026|EMPRESA|\n"
            + "|0990|9|\n"
            + "|9900|0000|1|\n"
            + "|9900|0000|1|\n"
            + "|9900|9900|3|\n"
            + "|9999|6|\n";
    Sped.SpedCheckResult result = Sped.checkStructure(badBlockAndDupAndMissing);
    assertFalse(result.valid());
    assertEquals(
        List.of(
            new Sped.SpedIssue(
                2, "0990", "block_count_mismatch", "block 0 count mismatch: declared 9, actual 2"),
            new Sped.SpedIssue(
                4, "9900", "duplicate_register_count", "duplicate 9900 count for register 0000"),
            new Sped.SpedIssue(
                0, "0990", "missing_register_count", "missing 9900 count for register 0990"),
            new Sped.SpedIssue(
                0, "9999", "missing_register_count", "missing 9900 count for register 9999")),
        result.issues());
  }
}
