package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

class CnesTypeTest {
  @Test
  void acceptsOneOrTwoAsciiDigitsWithEdgeWhitespace() {
    assertTrue(CnesType.isValid("01"));
    assertTrue(CnesType.isValid("02"));
    assertTrue(CnesType.isValid("22"));
    assertTrue(CnesType.isValid("73"));
    assertTrue(CnesType.isValid("85"));
    assertTrue(CnesType.isValid("1"));
    assertTrue(CnesType.isValid("2"));
    assertTrue(CnesType.isValid("4"));
    assertTrue(CnesType.isValid("5"));
    assertTrue(CnesType.isValid("7"));
    assertTrue(CnesType.isValid(" 01 "));
    assertTrue(CnesType.isValid("\n73\n"));
    assertTrue(CnesType.isValid(" 1 "));
    assertTrue(CnesType.isValid("01" + " ".repeat(254)));
    assertTrue(CnesType.isValid("1" + " ".repeat(255)));
  }

  @Test
  void rejectsUnknownCodesWrongLengthsNonAsciiAndOverlongInput() {
    assertFalse(CnesType.isValid("00"));
    assertFalse(CnesType.isValid("03"));
    assertFalse(CnesType.isValid("06"));
    assertFalse(CnesType.isValid("99"));
    assertFalse(CnesType.isValid("0"));
    assertFalse(CnesType.isValid("3"));
    assertFalse(CnesType.isValid("6"));
    assertFalse(CnesType.isValid("9"));
    assertFalse(CnesType.isValid(""));
    assertFalse(CnesType.isValid("   "));
    assertFalse(CnesType.isValid("001"));
    assertFalse(CnesType.isValid("0 1"));
    assertFalse(CnesType.isValid("1a"));
    assertFalse(CnesType.isValid("A1"));
    assertFalse(CnesType.isValid("01."));
    assertFalse(CnesType.isValid("０１"));
    assertFalse(CnesType.isValid("٠١"));
    assertFalse(CnesType.isValid("１"));
    assertFalse(CnesType.isValid("01" + " ".repeat(255)));
    assertFalse(CnesType.isValid("01" + " ".repeat(253) + "😀"));
    assertFalse(CnesType.isValid(null));
  }

  @Test
  void returnsRecordForValidCodeAndEmptyForInvalid() {
    assertEquals(
        Optional.of(new CnesType.CnesTypeInfo("01", "POSTO DE SAUDE")), CnesType.get("01"));
    assertEquals(Optional.of(new CnesType.CnesTypeInfo("01", "POSTO DE SAUDE")), CnesType.get("1"));
    assertEquals(
        Optional.of(new CnesType.CnesTypeInfo("07", "HOSPITAL ESPECIALIZADO")), CnesType.get("7"));
    assertEquals(
        Optional.of(new CnesType.CnesTypeInfo("05", "HOSPITAL GERAL")), CnesType.get(" 5 "));
    assertEquals(
        Optional.of(new CnesType.CnesTypeInfo("22", "CONSULTORIO ISOLADO")), CnesType.get("22"));
    assertEquals(
        Optional.of(new CnesType.CnesTypeInfo("73", "PRONTO ATENDIMENTO")), CnesType.get(" 73 "));
    assertEquals(
        Optional.of(new CnesType.CnesTypeInfo("85", "CENTRO DE IMUNIZACAO")), CnesType.get("85"));
    assertEquals(Optional.empty(), CnesType.get("00"));
    assertEquals(Optional.empty(), CnesType.get("03"));
    assertEquals(Optional.empty(), CnesType.get("3"));
    assertEquals(Optional.empty(), CnesType.get("99"));
    assertEquals(Optional.empty(), CnesType.get("001"));
    assertEquals(Optional.empty(), CnesType.get("0 1"));
    assertEquals(Optional.empty(), CnesType.get(""));
    assertEquals(Optional.empty(), CnesType.get("   "));
    assertEquals(Optional.empty(), CnesType.get("０１"));
    assertEquals(Optional.empty(), CnesType.get("01" + " ".repeat(255)));
    assertEquals(Optional.empty(), CnesType.get(null));
  }

  @Test
  void listsAllThirtyNineRecordsInAscendingCodeOrder() {
    List<CnesType.CnesTypeInfo> all = CnesType.list();
    assertEquals(39, all.size());
    assertEquals(new CnesType.CnesTypeInfo("01", "POSTO DE SAUDE"), all.getFirst());
    assertEquals(new CnesType.CnesTypeInfo("85", "CENTRO DE IMUNIZACAO"), all.getLast());
    for (int i = 1; i < all.size(); i++) {
      assertTrue(all.get(i - 1).code().compareTo(all.get(i).code()) < 0);
    }
  }
}
