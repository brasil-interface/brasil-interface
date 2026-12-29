package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;

class CteKeyTest {
  private static final String VALID = "35260747300005000101570010000000011000000010";
  private static final String SPACED = "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010";
  private static final String WRONG_DIGIT = "35260747300005000101570010000000011000000019";
  private static final String SPACED_WRONG_DIGIT =
      "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0019";
  private static final String MDFE = "35260747300005000101580010000000011000000014";
  private static final String NFE = "35260747300005000101550010000000011000000013";

  @Test
  void acceptsItsOwnKeyAndRefusesWrongDigitAnotherModelAndNull() {
    assertTrue(CteKey.isValid(VALID));
    assertTrue(CteKey.isValid(SPACED));
    assertTrue(CteKey.isValid("  " + VALID + " "));
    assertFalse(CteKey.isValid(WRONG_DIGIT));
    assertFalse(CteKey.isValid(MDFE));
    assertFalse(CteKey.isValid(NFE));
    assertFalse(CteKey.isValid(null));
  }

  @Test
  void formatAndParseDoNotCheckTheDigit() {
    assertEquals(SPACED_WRONG_DIGIT, CteKey.format(WRONG_DIGIT));
    assertEquals(WRONG_DIGIT, CteKey.parse(" " + CteKey.format(WRONG_DIGIT) + " "));
    assertEquals(VALID, CteKey.parse(SPACED));
  }

  @Test
  void formatAndParseNameTheRuleOfTheShapeOrTheModel() {
    assertEquals("cteKey.R1", ruleOf(VALID.substring(1)));
    assertEquals("cteKey.R1", ruleOf(""));
    assertEquals("cteKey.R1", ruleOf("1".repeat(257)));
    assertEquals("cteKey.R1", ruleOf(null));
    assertEquals("cteKey.R2", ruleOf(VALID.replace("3526", "35-26")));
    assertEquals("cteKey.R4", ruleOf("A" + VALID.substring(1)));
    assertEquals("cteKey.R5", ruleOf(NFE));
  }

  @Test
  void formatRaisesInvalidInputWithTheFunctionName() {
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> CteKey.format(null));
    assertEquals(ErrorKind.INVALID_INPUT, error.getKind());
    assertEquals("cteKey.format", error.getFunction());
  }

  @Test
  void getInfoReturnsTheFieldsOfValidKey() {
    assertEquals(
        new CteKey.CteKeyInfo(
            "35", "2026-07", "47300005000101", "57", "001", "000000001", "1", "00000001", "0"),
        CteKey.getInfo(SPACED));
  }

  @Test
  void getInfoRaisesInvalidCheckDigitWithTheRuleOfR6() {
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> CteKey.getInfo(WRONG_DIGIT));
    assertEquals(ErrorKind.INVALID_CHECK_DIGIT, error.getKind());
    assertEquals("cteKey.getInfo", error.getFunction());
    assertEquals("cteKey.R6", error.getRule());
  }

  @Test
  void buildPadsTheFieldsAndComputesTheDigit() {
    assertEquals(VALID, CteKey.build(input("47300005000101", "57", "1", "1")));
  }

  @Test
  void buildTakesTheCnpjOrTheCpfIssuer() {
    assertEquals("47300005000101", issuerOf("47.300.005/0001-01"));
    assertEquals("12ABC34501DE35", issuerOf("12.abc.345/01de-35"));
    assertEquals("00017286809725", issuerOf("172.868.097-25"));
    assertEquals("00017286809725", issuerOf("00017286809725"));
  }

  @Test
  void buildRefusesEachWrongFieldWithItsRuleAndName() {
    assertBuildError(withUf("20"), "uf", "cteKey.R12");
    assertBuildError(withYearMonth("2008-12"), "yearMonth", "cteKey.R13");
    assertBuildError(withYearMonth("2026-13"), "yearMonth", "cteKey.R13");
    assertBuildError(withIssuer("00000000000000"), "issuer", "cteKey.R14");
    assertBuildError(withIssuer("00117286809725"), "issuer", "cteKey.R14");
    assertBuildError(withModel("55"), "model", "cteKey.R5");
    assertBuildError(withModel("toString"), "model", "cteKey.R5");
    assertBuildError(withSeries("1000"), "series", "cteKey.R15");
    assertBuildError(withNumber("000"), "number", "cteKey.R15");
    assertBuildError(withEmissionType("2"), "emissionType", "cteKey.R16");
    assertBuildError(withEmissionType(""), "emissionType", "cteKey.R16");
    assertBuildError(withEmissionType("13"), "emissionType", "cteKey.R16");
    assertBuildError(withNumericCode("1"), "numericCode", "cteKey.R17");
  }

  @Test
  void buildRefusesNullFieldWithR11() {
    assertBuildError(withUf(null), "uf", "cteKey.R11");
    assertBuildError(withNumericCode(null), "numericCode", "cteKey.R11");
    assertBuildError(null, "fields", "cteKey.R11");
  }

  @Test
  void buildRefusesTheFirstWrongFieldInTheOrderOfTheKey() {
    assertBuildError(
        new CteKey.CteKeyInput("20", "2026-07", "47300005000101", "55", "1", "0", "1", "00000001"),
        "uf",
        "cteKey.R12");
    assertBuildError(
        new CteKey.CteKeyInput("35", "2026-07", "47300005000101", "57", "1000", "0", "1", "x"),
        "series",
        "cteKey.R15");
  }

  private static CteKey.CteKeyInput input(
      String issuer, String model, String series, String number) {
    return new CteKey.CteKeyInput("35", "2026-07", issuer, model, series, number, "1", "00000001");
  }

  private static CteKey.CteKeyInput withUf(@Nullable String uf) {
    return new CteKey.CteKeyInput(uf, "2026-07", "47300005000101", "57", "1", "1", "1", "00000001");
  }

  private static CteKey.CteKeyInput withYearMonth(String yearMonth) {
    return new CteKey.CteKeyInput(
        "35", yearMonth, "47300005000101", "57", "1", "1", "1", "00000001");
  }

  private static CteKey.CteKeyInput withIssuer(String issuer) {
    return input(issuer, "57", "1", "1");
  }

  private static CteKey.CteKeyInput withModel(String model) {
    return input("47300005000101", model, "1", "1");
  }

  private static CteKey.CteKeyInput withSeries(String series) {
    return input("47300005000101", "57", series, "1");
  }

  private static CteKey.CteKeyInput withNumber(String number) {
    return input("47300005000101", "57", "1", number);
  }

  private static CteKey.CteKeyInput withEmissionType(String emissionType) {
    return new CteKey.CteKeyInput(
        "35", "2026-07", "47300005000101", "57", "1", "1", emissionType, "00000001");
  }

  private static CteKey.CteKeyInput withNumericCode(@Nullable String numericCode) {
    return new CteKey.CteKeyInput(
        "35", "2026-07", "47300005000101", "57", "1", "1", "1", numericCode);
  }

  private static String issuerOf(String issuer) {
    return CteKey.getInfo(CteKey.build(withIssuer(issuer))).issuer();
  }

  private static void assertBuildError(
      CteKey.@Nullable CteKeyInput fields, String field, String rule) {
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> CteKey.build(fields));
    assertEquals(ErrorKind.INVALID_ARGUMENT, error.getKind());
    assertEquals("cteKey.build", error.getFunction());
    assertEquals(rule, error.getRule());
    assertEquals(field, error.getField().orElseThrow());
  }

  private static String ruleOf(@Nullable String value) {
    return assertThrows(BrasilInterfaceException.class, () -> CteKey.parse(value)).getRule();
  }
}
