package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class CourtTest {
  @Test
  void findsCodeWithSeparatorsAtAnyPlace() {
    var tjsp = new Court.CourtInfo("826", "8", "26", "TJSP", "Tribunal de Justiça de São Paulo");
    for (String v : List.of("8.26", "826", "8-26", " 8 26 ", "8..26", "826" + " ".repeat(253))) {
      assertTrue(Court.isValid(v), v);
      assertEquals(Optional.of(tjsp), Court.get(v), v);
    }
  }

  @Test
  void followsTheAnnexOrderOfTheStates() {
    assertEquals("TRE-SE", Court.get("6.25").orElseThrow().acronym());
    assertEquals("TRE-SP", Court.get("6.26").orElseThrow().acronym());
  }

  @Test
  void findsNothingForOtherCodesAndWrongShapes() {
    String fullwidth = new String(new int[] {0xFF18, 0xFF12, 0xFF16}, 0, 3);
    for (String v :
        List.of(
            "4.07",
            "6.90",
            "8.28",
            "9.14",
            "8/26",
            "82",
            "8260",
            fullwidth,
            "",
            "826" + " ".repeat(254))) {
      assertFalse(Court.isValid(v), v);
      assertEquals(Optional.empty(), Court.get(v), v);
    }
    assertFalse(Court.isValid(null));
    assertEquals(Optional.empty(), Court.get(null));
  }

  @Test
  void listsThe107CodesInOrder() {
    List<String> codes = Court.list().stream().map(Court.CourtInfo::code).toList();
    assertEquals(107, codes.size());
    assertEquals(codes.stream().sorted().toList(), codes);
  }
}
