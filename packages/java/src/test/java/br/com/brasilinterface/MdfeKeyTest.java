package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;

class MdfeKeyTest {
  private static final String VALID = "35260747300005000101580010000000011000000014";
  private static final String SPACED = "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014";
  private static final String WRONG_DIGIT = "35260747300005000101580010000000011000000015";
  private static final String SPACED_WRONG_DIGIT =
      "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0015";
  private static final String CTE = "35260747300005000101570010000000011000000010";
  private static final String NFE = "35260747300005000101550010000000011000000013";

  @Test
  void acceptsItsOwnKeyAndRefusesWrongDigitAnotherModelAndNull() {
    assertTrue(MdfeKey.isValid(VALID));
    assertTrue(MdfeKey.isValid(SPACED));
    assertTrue(MdfeKey.isValid("  " + VALID + " "));
    assertFalse(MdfeKey.isValid(WRONG_DIGIT));
    assertFalse(MdfeKey.isValid(CTE));
    assertFalse(MdfeKey.isValid(NFE));
    assertFalse(MdfeKey.isValid(null));
  }

  @Test
  void formatAndParseDoNotCheckTheDigit() {
    assertEquals(SPACED_WRONG_DIGIT, MdfeKey.format(WRONG_DIGIT));
    assertEquals(WRONG_DIGIT, MdfeKey.parse(" " + MdfeKey.format(WRONG_DIGIT) + " "));
    assertEquals(VALID, MdfeKey.parse(SPACED));
  }

  @Test
  void formatAndParseNameTheRuleOfTheShapeOrTheModel() {
    assertEquals("mdfeKey.R1", ruleOf(VALID.substring(1)));
    assertEquals("mdfeKey.R1", ruleOf(""));
    assertEquals("mdfeKey.R1", ruleOf("1".repeat(257)));
    assertEquals("mdfeKey.R1", ruleOf(null));
    assertEquals("mdfeKey.R2", ruleOf(VALID.replace("3526", "35-26")));
    assertEquals("mdfeKey.R4", ruleOf("A" + VALID.substring(1)));
    assertEquals("mdfeKey.R5", ruleOf(CTE));
  }

  @Test
  void formatRaisesInvalidInputWithTheFunctionName() {
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> MdfeKey.format(null));
    assertEquals(ErrorKind.INVALID_INPUT, error.getKind());
    assertEquals("mdfeKey.format", error.getFunction());
  }

  @Test
  void getInfoReturnsTheFieldsOfValidKey() {
    assertEquals(
        new MdfeKey.MdfeKeyInfo(
            "35", "2026-07", "47300005000101", "58", "001", "000000001", "1", "00000001", "4"),
        MdfeKey.getInfo(SPACED));
  }

  @Test
  void getInfoRaisesInvalidCheckDigitWithTheRuleOfR6() {
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> MdfeKey.getInfo(WRONG_DIGIT));
    assertEquals(ErrorKind.INVALID_CHECK_DIGIT, error.getKind());
    assertEquals("mdfeKey.getInfo", error.getFunction());
    assertEquals("mdfeKey.R6", error.getRule());
  }

  @Test
  void buildPadsTheFieldsAndComputesTheDigit() {
    assertEquals(VALID, MdfeKey.build(input("47300005000101", "1", "1")));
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
    assertBuildError(withUf("20"), "uf", "mdfeKey.R12");
    assertBuildError(withYearMonth("2011-12"), "yearMonth", "mdfeKey.R13");
    assertBuildError(withYearMonth("2026-13"), "yearMonth", "mdfeKey.R13");
    assertBuildError(withIssuer("00000000000000"), "issuer", "mdfeKey.R14");
    assertBuildError(withIssuer("00117286809725"), "issuer", "mdfeKey.R14");
    assertBuildError(withSeries("1000"), "series", "mdfeKey.R15");
    assertBuildError(withNumber("0"), "number", "mdfeKey.R15");
    assertBuildError(withEmissionType("4"), "emissionType", "mdfeKey.R16");
    assertBuildError(withEmissionType(""), "emissionType", "mdfeKey.R16");
    assertBuildError(withNumericCode("1"), "numericCode", "mdfeKey.R17");
  }

  @Test
  void buildRefusesNullFieldWithR11() {
    assertBuildError(withUf(null), "uf", "mdfeKey.R11");
    assertBuildError(withNumericCode(null), "numericCode", "mdfeKey.R11");
    assertBuildError(null, "fields", "mdfeKey.R11");
  }

  @Test
  void buildRefusesTheFirstWrongFieldInTheOrderOfTheKey() {
    assertBuildError(
        new MdfeKey.MdfeKeyInput("35", "2026-07", "47300005000101", "1000", "0", "1", "x"),
        "series",
        "mdfeKey.R15");
    assertBuildError(
        new MdfeKey.MdfeKeyInput("35", "2011-12", "47300005000101", "1", "0", "1", "x"),
        "yearMonth",
        "mdfeKey.R13");
  }

  @Test
  void buildFitsTheSeriesToTheIssuer() {
    String cpf = "172.868.097-25";
    assertEquals("920", MdfeKey.getInfo(MdfeKey.build(person(cpf, "920", "1"))).series());
    assertEquals("001", MdfeKey.getInfo(MdfeKey.build(person(cpf, "1", "3"))).series());
    assertBuildError(person(cpf, "1", "1"), "series", "mdfeKey.R18");
    assertBuildError(withSeries("969"), "series", "mdfeKey.R18");
  }

  private static MdfeKey.MdfeKeyInput person(String issuer, String series, String emissionType) {
    return new MdfeKey.MdfeKeyInput("35", "2026-07", issuer, series, "1", emissionType, "00000001");
  }

  private static MdfeKey.MdfeKeyInput input(String issuer, String series, String number) {
    return new MdfeKey.MdfeKeyInput("35", "2026-07", issuer, series, number, "1", "00000001");
  }

  private static MdfeKey.MdfeKeyInput withUf(@Nullable String uf) {
    return new MdfeKey.MdfeKeyInput(uf, "2026-07", "47300005000101", "1", "1", "1", "00000001");
  }

  private static MdfeKey.MdfeKeyInput withYearMonth(String yearMonth) {
    return new MdfeKey.MdfeKeyInput("35", yearMonth, "47300005000101", "1", "1", "1", "00000001");
  }

  private static MdfeKey.MdfeKeyInput withIssuer(String issuer) {
    return input(issuer, "1", "1");
  }

  private static MdfeKey.MdfeKeyInput withSeries(String series) {
    return input("47300005000101", series, "1");
  }

  private static MdfeKey.MdfeKeyInput withNumber(String number) {
    return input("47300005000101", "1", number);
  }

  private static MdfeKey.MdfeKeyInput withEmissionType(String emissionType) {
    return new MdfeKey.MdfeKeyInput(
        "35", "2026-07", "47300005000101", "1", "1", emissionType, "00000001");
  }

  private static MdfeKey.MdfeKeyInput withNumericCode(@Nullable String numericCode) {
    return new MdfeKey.MdfeKeyInput("35", "2026-07", "47300005000101", "1", "1", "1", numericCode);
  }

  private static String issuerOf(String issuer) {
    return MdfeKey.getInfo(MdfeKey.build(person(issuer, "1", "3"))).issuer();
  }

  private static void assertBuildError(
      MdfeKey.@Nullable MdfeKeyInput fields, String field, String rule) {
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> MdfeKey.build(fields));
    assertEquals(ErrorKind.INVALID_ARGUMENT, error.getKind());
    assertEquals("mdfeKey.build", error.getFunction());
    assertEquals(rule, error.getRule());
    assertEquals(field, error.getField().orElseThrow());
  }

  private static String ruleOf(@Nullable String value) {
    return assertThrows(BrasilInterfaceException.class, () -> MdfeKey.parse(value)).getRule();
  }
}
