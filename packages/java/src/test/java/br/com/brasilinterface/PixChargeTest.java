package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class PixChargeTest {
  private static final String RECEIVER = "cobranca@example.com";

  private static PixCharge.DueChargeInput due(
      Optional<String> fineType,
      Optional<String> fineValue,
      Optional<String> interestType,
      Optional<String> interestValue,
      Optional<String> discountType,
      Optional<String> discountValue,
      Optional<String> discountDate) {
    return new PixCharge.DueChargeInput(
        RECEIVER,
        "37.00",
        "2026-07-31",
        "11222333000181",
        "Empresa de Alimentos SA",
        Optional.empty(),
        fineType,
        fineValue,
        interestType,
        interestValue,
        Optional.empty(),
        Optional.empty(),
        discountType,
        discountValue,
        discountDate,
        Optional.empty());
  }

  @Test
  void anImmediateChargeIsJsonThatReadsBack() {
    String payerName = "Ana \"Naná\" \\ Souza";
    PixCharge.ImmediateChargeInput fields =
        new PixCharge.ImmediateChargeInput(
            RECEIVER,
            "37.00",
            Optional.of("11222333000181"),
            Optional.of(payerName),
            Optional.empty(),
            Optional.empty());
    assertEquals(
        "{\"calendario\":{\"expiracao\":86400},"
            + "\"devedor\":{\"cnpj\":\"11222333000181\",\"nome\":\"Ana \\\"Naná\\\" \\\\ Souza\"},"
            + "\"valor\":{\"original\":\"37.00\"},\"chave\":\"cobranca@example.com\"}",
        PixCharge.buildImmediate(fields));
  }

  @Test
  void dueDateChargeIsJsonThatReadsBack() {
    String body =
        PixCharge.buildDue(
            due(
                Optional.of("2"),
                Optional.of("2"),
                Optional.of("3"),
                Optional.of("1"),
                Optional.of("1"),
                Optional.of("5.5"),
                Optional.of("2026-07-20")));
    assertEquals(
        "{\"calendario\":{\"dataDeVencimento\":\"2026-07-31\",\"validadeAposVencimento\":30},"
            + "\"devedor\":{\"cnpj\":\"11222333000181\",\"nome\":\"Empresa de Alimentos SA\"},"
            + "\"valor\":{\"original\":\"37.00\","
            + "\"multa\":{\"modalidade\":2,\"valorPerc\":\"2.00\"},"
            + "\"juros\":{\"modalidade\":3,\"valorPerc\":\"1.00\"},"
            + "\"desconto\":{\"modalidade\":1,"
            + "\"descontoDataFixa\":[{\"data\":\"2026-07-20\",\"valorPerc\":\"5.50\"}]}},"
            + "\"chave\":\"cobranca@example.com\"}",
        body);
  }

  @Test
  void anErrorNamesTheFieldAndTheRule() {
    PixCharge.DueChargeInput fields =
        due(
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.of("2026-07-20"));
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> PixCharge.buildDue(fields));
    assertEquals(ErrorKind.INVALID_ARGUMENT, error.getKind());
    assertEquals("pixCharge.buildDue", error.getFunction());
    assertEquals(Optional.of("discountDate"), error.getField());
    assertEquals("pixCharge.R15", error.getRule());
  }

  @Test
  void refusesNullRecordAndReceiver() {
    BrasilInterfaceException none = refused(() -> PixCharge.buildImmediate(null));
    assertEquals(Optional.of("fields"), none.getField());
    BrasilInterfaceException noDue = refused(() -> PixCharge.buildDue(null));
    assertEquals(Optional.of("fields"), noDue.getField());
    BrasilInterfaceException receiver =
        refused(
            () ->
                PixCharge.buildImmediate(
                    new PixCharge.ImmediateChargeInput(
                        null,
                        "37.00",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(Optional.of("receiver"), receiver.getField());
    assertEquals("pixCharge.R3", receiver.getRule());
  }

  @Test
  void nullTxidIsNotValid() {
    assertFalse(PixCharge.isValidTxid(null));
  }

  @Test
  void closedDaysMustBeDateList() {
    BrasilInterfaceException error =
        refused(() -> PixCharge.getLastPaymentDate("2026-07-31", 0, null));
    assertEquals(Optional.of("closedDays"), error.getField());
    assertEquals("pixCharge.R17", error.getRule());
  }

  private static BrasilInterfaceException refused(Executable call) {
    return assertThrows(BrasilInterfaceException.class, call);
  }

  @Test
  void theClosedDaysAreNotChanged() {
    List<String> closed = new ArrayList<>(List.of("2026-08-03", "2026-07-31"));
    assertEquals("2026-08-04", PixCharge.getLastPaymentDate("2026-07-31", 0, closed));
    assertEquals(List.of("2026-08-03", "2026-07-31"), closed);
  }
}
