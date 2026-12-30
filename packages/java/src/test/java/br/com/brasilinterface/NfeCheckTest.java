package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.List;
import org.junit.jupiter.api.Test;

class NfeCheckTest {
  private static final String VALID_KEY = "35260747300005000101550010000000011000000013";
  private static final String VALID_ISSUER = "47.300.005/0001-01";
  private static final String OTHER_ISSUER = "11.222.333/0001-81";
  private static final String VALID_CPF = "52998224725";

  @Test
  void expectedTotalComputesVnf() {
    assertEquals(11000L, NfeCheck.expectedTotal(10000L, 500L, 200L, 1700L));
    assertEquals(0L, NfeCheck.expectedTotal(0L, 0L, 0L, 0L));
  }

  @Test
  void expectedTotalRejectsNegativeAmountsWithR1() {
    for (long[] args :
        new long[][] {
          {-1, 0, 0, 0},
          {0, -1, 0, 0},
          {0, 0, -1, 0},
          {0, 0, 0, -1}
        }) {
      BrasilInterfaceException error =
          assertThrows(
              BrasilInterfaceException.class,
              () -> NfeCheck.expectedTotal(args[0], args[1], args[2], args[3]));
      assertEquals(ErrorKind.INVALID_INPUT, error.getKind());
      assertEquals("nfeCheck.expectedTotal", error.getFunction());
      assertEquals("nfeCheck.R1", error.getRule());
    }
  }

  @Test
  void checkReturnsEmptyForValidFields() {
    assertEquals(List.of(), NfeCheck.check(VALID_KEY, VALID_ISSUER, "", 10000, 500, 0, 500, 10000));
    assertEquals(
        List.of(), NfeCheck.check(VALID_KEY, VALID_ISSUER, "   ", 10000, 0, 0, 0, 10000));
    assertEquals(List.of(), NfeCheck.check(VALID_KEY, VALID_ISSUER, null, 10000, 0, 0, 0, 10000));
    assertEquals(
        List.of(), NfeCheck.check(VALID_KEY, VALID_ISSUER, VALID_CPF, 10000, 0, 0, 0, 10000));
    assertEquals(
        List.of(), NfeCheck.check(VALID_KEY, VALID_ISSUER, OTHER_ISSUER, 10000, 0, 0, 0, 10000));
  }

  @Test
  void checkReportsIssuesInFixedOrder() {
    assertEquals(
        List.of(
            "invalid_access_key",
            "invalid_issuer_cnpj",
            "invalid_recipient_document",
            "total_mismatch"),
        NfeCheck.check(
            "35260747300005000101550010000000011000000014",
            "47300005000102",
            "123",
            10000,
            0,
            0,
            0,
            9999));
  }

  @Test
  void checkReportsIssuerKeyMismatchOnlyWhenBothValid() {
    assertEquals(
        List.of("issuer_key_mismatch"),
        NfeCheck.check(VALID_KEY, OTHER_ISSUER, "", 10000, 0, 0, 0, 10000));
    assertEquals(
        List.of("invalid_access_key"),
        NfeCheck.check("bad", OTHER_ISSUER, "", 10000, 0, 0, 0, 10000));
    assertEquals(
        List.of("invalid_issuer_cnpj"),
        NfeCheck.check(VALID_KEY, "bad", "", 10000, 0, 0, 0, 10000));
  }

  @Test
  void checkReportsNegativeAmountWithoutTotalMismatch() {
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.check(VALID_KEY, VALID_ISSUER, "", -100, 0, 0, 0, -100));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.check(VALID_KEY, VALID_ISSUER, "", 100, 0, 0, 0, -1));
  }

  @Test
  void checkItemReturnsEmptyForValidCstAndCsosn() {
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "000", "2.5", "10.00", 2500));
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "101", "3", "0.3333", 100));
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "000", " 2 ", " 10.00 ", 2000));
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", 2001));
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", 1999));
  }

  @Test
  void checkItemReportsIssuesInFixedOrder() {
    assertEquals(
        List.of("invalid_ncm", "invalid_cfop", "invalid_tax_situation", "item_total_mismatch"),
        NfeCheck.checkItem("00000000", "9999", "99", "2", "10.00", 2500));
    assertEquals(
        List.of("item_total_mismatch"),
        NfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", 2002));
  }

  @Test
  void checkItemReportsNegativeAmountWithoutTotalMismatch() {
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "-1", "10.00", 0));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "2", "-1.00", 0));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "2", "10.00", -1));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "1.12345", "10.00", 0));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "1", "1.12345678901", 0));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "100000000000", "1", 0));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", "1,5", "10.00", 0));
    assertEquals(
        List.of("negative_amount"),
        NfeCheck.checkItem("01012100", "5102", "000", null, "10.00", 0));
  }

  @Test
  void checkItemRoundsHalfEvenAndDoesNotOverflow() {
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "000", "1", "0.025", 2));
    assertEquals(
        List.of("item_total_mismatch"),
        NfeCheck.checkItem("01012100", "5102", "000", "1", "0.025", 4));
    assertEquals(List.of(), NfeCheck.checkItem("01012100", "5102", "000", "1", "0.035", 4));
    assertEquals(
        List.of("item_total_mismatch"),
        NfeCheck.checkItem("01012100", "5102", "000", "1", "0.035", 2));
    assertEquals(
        List.of("item_total_mismatch"),
        NfeCheck.checkItem("01012100", "5102", "000", "99999999999", "99999999999", 0));
  }
}
