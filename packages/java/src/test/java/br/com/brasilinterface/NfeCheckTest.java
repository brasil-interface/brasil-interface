package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.List;
import org.jspecify.annotations.Nullable;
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

  private static List<String> check(
      @Nullable String accessKey,
      @Nullable String issuerCnpj,
      @Nullable String recipientDocument,
      long productsTotalCents,
      long discountCents,
      long icmsDesonCents,
      long additionsCents,
      long invoiceTotalCents) {
    return NfeCheck.check(
        new NfeCheck.NfeCheckInput(
            accessKey,
            issuerCnpj,
            recipientDocument,
            productsTotalCents,
            discountCents,
            icmsDesonCents,
            additionsCents,
            invoiceTotalCents));
  }

  private static List<String> checkItem(
      @Nullable String ncmCode,
      @Nullable String cfopCode,
      @Nullable String taxSituation,
      @Nullable String quantity,
      @Nullable String unitPrice,
      long itemTotalCents) {
    return NfeCheck.checkItem(
        new NfeCheck.NfeCheckItemInput(
            ncmCode, cfopCode, taxSituation, quantity, unitPrice, itemTotalCents));
  }

  @Test
  void checkReturnsEmptyForValidFields() {
    assertEquals(List.of(), check(VALID_KEY, VALID_ISSUER, "", 10000, 500, 0, 500, 10000));
    assertEquals(List.of(), check(VALID_KEY, VALID_ISSUER, "   ", 10000, 0, 0, 0, 10000));
    assertEquals(List.of(), check(VALID_KEY, VALID_ISSUER, null, 10000, 0, 0, 0, 10000));
    assertEquals(List.of(), check(VALID_KEY, VALID_ISSUER, VALID_CPF, 10000, 0, 0, 0, 10000));
    assertEquals(List.of(), check(VALID_KEY, VALID_ISSUER, OTHER_ISSUER, 10000, 0, 0, 0, 10000));
  }

  @Test
  void checkReportsIssuesInFixedOrder() {
    assertEquals(
        List.of(
            "invalid_access_key",
            "invalid_issuer_cnpj",
            "invalid_recipient_document",
            "total_mismatch"),
        check(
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
        List.of("issuer_key_mismatch"), check(VALID_KEY, OTHER_ISSUER, "", 10000, 0, 0, 0, 10000));
    assertEquals(
        List.of("invalid_access_key"), check("bad", OTHER_ISSUER, "", 10000, 0, 0, 0, 10000));
    assertEquals(
        List.of("invalid_issuer_cnpj"), check(VALID_KEY, "bad", "", 10000, 0, 0, 0, 10000));
  }

  @Test
  void checkReportsNegativeAmountWithoutTotalMismatch() {
    assertEquals(
        List.of("negative_amount"), check(VALID_KEY, VALID_ISSUER, "", -100, 0, 0, 0, -100));
    assertEquals(
        List.of("negative_amount"), check(VALID_KEY, VALID_ISSUER, "", 100, -1, 0, 0, 100));
    assertEquals(
        List.of("negative_amount"), check(VALID_KEY, VALID_ISSUER, "", 100, 0, -1, 0, 100));
    assertEquals(
        List.of("negative_amount"), check(VALID_KEY, VALID_ISSUER, "", 100, 0, 0, -1, 100));
    assertEquals(List.of("negative_amount"), check(VALID_KEY, VALID_ISSUER, "", 100, 0, 0, 0, -1));
  }

  @Test
  void checkItemReturnsEmptyForValidCstAndCsosn() {
    assertEquals(List.of(), checkItem("01012100", "5102", "000", "2.5", "10.00", 2500));
    assertEquals(List.of(), checkItem("01012100", "5102", "101", "3", "0.3333", 100));
    assertEquals(List.of(), checkItem("01012100", "5102", "000", " 2 ", " 10.00 ", 2000));
    assertEquals(List.of(), checkItem("01012100", "5102", "000", "2", "10.00", 2001));
    assertEquals(List.of(), checkItem("01012100", "5102", "000", "2", "10.00", 1999));
  }

  @Test
  void checkItemReportsIssuesInFixedOrder() {
    assertEquals(
        List.of("invalid_ncm", "invalid_cfop", "invalid_tax_situation", "item_total_mismatch"),
        checkItem("00000000", "9999", "99", "2", "10.00", 2500));
    assertEquals(
        List.of("item_total_mismatch"), checkItem("01012100", "5102", "000", "2", "10.00", 2002));
  }

  @Test
  void checkItemReportsNegativeAmountWithoutTotalMismatch() {
    assertEquals(List.of("invalid_amount"), checkItem("01012100", "5102", "000", "-1", "10.00", 0));
    assertEquals(List.of("invalid_amount"), checkItem("01012100", "5102", "000", "2", "-1.00", 0));
    assertEquals(List.of("invalid_amount"), checkItem("01012100", "5102", "000", "2", "10.00", -1));
    assertEquals(
        List.of("invalid_amount"), checkItem("01012100", "5102", "000", "1.12345", "10.00", 0));
    assertEquals(
        List.of("invalid_amount"), checkItem("01012100", "5102", "000", "1", "1.12345678901", 0));
    assertEquals(
        List.of("invalid_amount"), checkItem("01012100", "5102", "000", "100000000000", "1", 0));
    assertEquals(
        List.of("invalid_amount"), checkItem("01012100", "5102", "000", "1,5", "10.00", 0));
    assertEquals(List.of("invalid_amount"), checkItem("01012100", "5102", "000", null, "10.00", 0));
  }

  @Test
  void checkItemRoundsHalfEvenAndDoesNotOverflow() {
    assertEquals(List.of(), checkItem("01012100", "5102", "000", "1", "0.025", 2));
    assertEquals(
        List.of("item_total_mismatch"), checkItem("01012100", "5102", "000", "1", "0.025", 4));
    assertEquals(List.of(), checkItem("01012100", "5102", "000", "1", "0.035", 4));
    assertEquals(
        List.of("item_total_mismatch"), checkItem("01012100", "5102", "000", "1", "0.035", 2));
    assertEquals(
        List.of("item_total_mismatch"),
        checkItem("01012100", "5102", "000", "99999999999", "99999999999", 0));
  }

  @Test
  void missingRecordIsRefused() {
    BrasilInterfaceException check =
        assertThrows(BrasilInterfaceException.class, () -> NfeCheck.check(null));
    assertEquals(ErrorKind.INVALID_ARGUMENT, check.getKind());
    assertEquals("nfeCheck.check", check.getFunction());
    assertEquals("nfeCheck.R3", check.getRule());
    BrasilInterfaceException item =
        assertThrows(BrasilInterfaceException.class, () -> NfeCheck.checkItem(null));
    assertEquals(ErrorKind.INVALID_ARGUMENT, item.getKind());
    assertEquals("nfeCheck.checkItem", item.getFunction());
    assertEquals("nfeCheck.R4", item.getRule());
  }
}
