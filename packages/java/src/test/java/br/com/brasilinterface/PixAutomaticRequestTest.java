package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class PixAutomaticRequestTest {
  private static final String ID = "RR1234567820240115abcdefghijk";

  private static PixAutomatic.ConfirmationInput confirmation(
      String id,
      String expiresAt,
      String taxId,
      String ispb,
      String account,
      Optional<String> branch) {
    return new PixAutomatic.ConfirmationInput(id, expiresAt, taxId, ispb, account, branch);
  }

  private static PixAutomatic.RecurringChargeInput charge(
      String amount,
      String dueDate,
      String type,
      Optional<String> adjust,
      Optional<String> message) {
    return new PixAutomatic.RecurringChargeInput(
        ID, amount, dueDate, "012682", type, Optional.of("9708"), adjust, message);
  }

  @Test
  void confirmationIsJsonThatReadsBack() {
    String body =
        PixAutomatic.buildConfirmation(
            confirmation(
                "RN123456782024011577825445612",
                "2023-12-20T12:17:11.926Z",
                "11222333000181",
                "91193552",
                "550689",
                Optional.of("2569")));
    assertEquals(
        "{\"idRec\":\"RN123456782024011577825445612\",\"calendario\":{\"dataExpiracaoSolicitacao\":"
            + "\"2023-12-20T12:17:11.926Z\"},\"destinatario\":"
            + "{\"agencia\":\"2569\",\"conta\":\"550689\","
            + "\"cnpj\":\"11222333000181\",\"ispbParticipante\":\"91193552\"}}",
        body);
  }

  @Test
  void confirmationNamesTheFieldThatIsWrong() {
    String ok = "2026-01-31T23:59:59-03:00";
    assertEquals(
        "pixAutomatic.R9",
        refused(
                () ->
                    PixAutomatic.buildConfirmation(
                        confirmation("R1", ok, "12345678909", "91193552", "1", Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R10",
        refused(
                () ->
                    PixAutomatic.buildConfirmation(
                        confirmation(
                            ID,
                            "2026-01-31 23:59:59",
                            "12345678909",
                            "91193552",
                            "1",
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R10",
        refused(
                () ->
                    PixAutomatic.buildConfirmation(
                        confirmation(
                            ID,
                            "2026-02-30T23:59:59Z",
                            "12345678909",
                            "91193552",
                            "1",
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R11",
        refused(
                () ->
                    PixAutomatic.buildConfirmation(
                        confirmation(ID, ok, "123", "91193552", "1", Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R11",
        refused(
                () ->
                    PixAutomatic.buildConfirmation(
                        confirmation(ID, ok, "12345678909", "9119355a", "1", Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R11",
        refused(
                () ->
                    PixAutomatic.buildConfirmation(
                        confirmation(
                            ID, ok, "12345678909", "91193552", "a".repeat(21), Optional.empty())))
            .getRule());
    BrasilInterfaceException branch =
        refused(
            () ->
                PixAutomatic.buildConfirmation(
                    confirmation(ID, ok, "12345678909", "91193552", "1", Optional.of("12345"))));
    assertEquals(Optional.of("branch"), branch.getField());
    assertEquals(
        Optional.of("fields"), refused(() -> PixAutomatic.buildConfirmation(null)).getField());
    assertEquals("pixAutomatic.R11", branch.getRule());
  }

  @Test
  void chargeIsJsonThatReadsBackAndSaysWhatIsWrong() {
    assertEquals(
        "{\"idRec\":\""
            + ID
            + "\",\"infoAdicional\":\"Servico\","
            + "\"calendario\":{\"dataDeVencimento\":\"2024-04-15\"},"
            + "\"valor\":{\"original\":\"106.07\"},"
            + "\"ajusteDiaUtil\":false,\"recebedor\":{\"agencia\":\"9708\",\"conta\":\"012682\","
            + "\"tipoConta\":\"POUPANCA\"}}",
        PixAutomatic.buildCharge(
            charge(
                "106.07", "2024-04-15", "POUPANCA", Optional.of("false"), Optional.of("Servico"))));
    assertEquals(
        "pixAutomatic.R7",
        refused(
                () ->
                    PixAutomatic.buildCharge(
                        charge("0", "2024-04-15", "CORRENTE", Optional.empty(), Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R6",
        refused(
                () ->
                    PixAutomatic.buildCharge(
                        charge(
                            "1.00", "2024-04-31", "CORRENTE", Optional.empty(), Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R12",
        refused(
                () ->
                    PixAutomatic.buildCharge(
                        charge(
                            "1.00", "2024-04-15", "CONJUNTA", Optional.empty(), Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R13",
        refused(
                () ->
                    PixAutomatic.buildCharge(
                        charge(
                            "1.00",
                            "2024-04-15",
                            "CORRENTE",
                            Optional.of("yes"),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R4",
        refused(
                () ->
                    PixAutomatic.buildCharge(
                        charge(
                            "1.00",
                            "2024-04-15",
                            "CORRENTE",
                            Optional.empty(),
                            Optional.of("a" + (char) 1 + "b"))))
            .getRule());
    assertEquals(
        "pixAutomatic.R4",
        refused(
                () ->
                    PixAutomatic.buildCharge(
                        charge(
                            "1.00",
                            "2024-04-15",
                            "CORRENTE",
                            Optional.empty(),
                            Optional.of("m".repeat(141)))))
            .getRule());
    assertEquals(Optional.of("fields"), refused(() -> PixAutomatic.buildCharge(null)).getField());
  }

  private static BrasilInterfaceException refused(Executable call) {
    return assertThrows(BrasilInterfaceException.class, call);
  }
}
