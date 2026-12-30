package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Locale;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;

class NfseDpsTest {
  private static final String CNPJ_ID = "DPS355030824730000500010100001000000000000001";
  private static final String CNPJ_ALNUM_ID = "DPS3550308212ABC34501DE3500001000000000000001";
  private static final String CPF_ID = "DPS355030810001234567890900001000000000000001";

  @Test
  void acceptsValidCnpjAlnumCnpjAndCpfIdsWithSpacesAndLowerCase() {
    assertTrue(NfseDps.isValidId(CNPJ_ID));
    assertTrue(NfseDps.isValidId(CNPJ_ALNUM_ID));
    assertTrue(NfseDps.isValidId(CPF_ID));
    assertTrue(NfseDps.isValidId("  dps 3550308 212abc34501de35 00001 000000000000001  "));
  }

  @Test
  void rejectsInvalidIdsWithoutRaising() {
    assertFalse(NfseDps.isValidId("DPS355030811111234567890900001000000000000001"));
    assertFalse(NfseDps.isValidId("NFS355030824730000500010100001000000000000001"));
    assertFalse(NfseDps.isValidId("DPS355030834730000500010100001000000000000001"));
    assertFalse(NfseDps.isValidId(""));
    assertFalse(NfseDps.isValidId(null));
    assertFalse(NfseDps.isValidId("1".repeat(257)));
  }

  @Test
  void parseIdReturnsFieldsAndStripsCpfPrefix() {
    assertEquals(
        new NfseDps.NfseDpsIdInfo("3550308", "2", "47300005000101", "00001", "000000000000001"),
        NfseDps.parseId(CNPJ_ID));
    assertEquals(
        new NfseDps.NfseDpsIdInfo("3550308", "2", "12ABC34501DE35", "00001", "000000000000001"),
        NfseDps.parseId(CNPJ_ALNUM_ID.toLowerCase(Locale.ROOT)));
    assertEquals(
        new NfseDps.NfseDpsIdInfo("3550308", "1", "12345678909", "00001", "000000000000001"),
        NfseDps.parseId(CPF_ID));
  }

  @Test
  void parseIdRaisesInvalidInputWithRuleR1() {
    assertParseRule("bad");
    assertParseRule(null);
    assertParseRule("1".repeat(257));
  }

  @Test
  void buildIdTrimsUpperCasesAndZeroPadsFields() {
    assertEquals(CNPJ_ID, NfseDps.buildId(input("3550308", "2", "47300005000101", "1", "1")));
    assertEquals(
        CNPJ_ALNUM_ID,
        NfseDps.buildId(input("\u00A03550308 ", " 2 ", " 12abc34501de35 ", " 1 ", " 1 ")));
    assertEquals(CPF_ID, NfseDps.buildId(input("3550308", "1", "12345678909", "1", "1")));
  }

  @Test
  void buildIdRaisesInvalidInputWithRuleR3() {
    assertBuildRule(input("355030", "2", "47300005000101", "1", "1"));
    assertBuildRule(input("3550308", "3", "47300005000101", "1", "1"));
    assertBuildRule(input("3550308", "1", "1234567890A", "1", "1"));
    assertBuildRule(input("3550308", "1", "1234567890", "1", "1"));
    assertBuildRule(input("3550308", "2", "4730000500010", "1", "1"));
    assertBuildRule(input("3550308", "2", "4730000500010{", "1", "1"));
    assertBuildRule(input("3550308", "2", "47300005000101", "", "1"));
    assertBuildRule(input("3550308", "2", "47300005000101", "123456", "1"));
    assertBuildRule(input("3550308", "2", "47300005000101", "1", "1234567890123456"));
    assertBuildRule(input(null, "2", "47300005000101", "1", "1"));
    assertBuildRule(input("3550308", null, "47300005000101", "1", "1"));
    assertBuildRule(input("3550308", "2", null, "1", "1"));
    assertBuildRule(input("3550308", "2", "47300005000101", null, "1"));
    assertBuildRule(input("3550308", "2", "47300005000101", "1", null));
    assertBuildRule(null);
  }

  private static NfseDps.NfseDpsIdInput input(
      @Nullable String municipalityCode,
      @Nullable String inscType,
      @Nullable String insc,
      @Nullable String series,
      @Nullable String number) {
    return new NfseDps.NfseDpsIdInput(municipalityCode, inscType, insc, series, number);
  }

  private static void assertParseRule(@Nullable String value) {
    BrasilInterfaceException e =
        assertThrows(BrasilInterfaceException.class, () -> NfseDps.parseId(value));
    assertEquals(ErrorKind.INVALID_INPUT, e.getKind());
    assertEquals("nfseDps.parseId", e.getFunction());
    assertEquals("nfseDps.R1", e.getRule());
  }

  private static void assertBuildRule(NfseDps.@Nullable NfseDpsIdInput fields) {
    BrasilInterfaceException e =
        assertThrows(BrasilInterfaceException.class, () -> NfseDps.buildId(fields));
    assertEquals(ErrorKind.INVALID_INPUT, e.getKind());
    assertEquals("nfseDps.buildId", e.getFunction());
    assertEquals("nfseDps.R3", e.getRule());
  }
}
