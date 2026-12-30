package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class PixAutomaticTest {
  private static final String ID = "RR1234567820240115abcdefghijk";
  private static final String BAD_DATE_ID = "RR1234567820240230abcdefghijk";

  private static PixAutomatic.RecurrenceInput recurrence(
      Optional<String> endDate,
      Optional<String> description,
      Optional<String> amount,
      Optional<String> minimumAmount,
      Optional<String> location,
      Optional<String> txid) {
    return new PixAutomatic.RecurrenceInput(
        "63100862",
        "123.456.789-09",
        "Fulano de Tal",
        "2024-04-01",
        "MENSAL",
        "NAO_PERMITE",
        endDate,
        description,
        amount,
        minimumAmount,
        location,
        txid);
  }

  @Test
  void recurrenceIsJsonThatReadsBack() {
    PixAutomatic.RecurrenceInput fields =
        new PixAutomatic.RecurrenceInput(
            "63100862",
            "123.456.789-09",
            "Fulano de Tal",
            "2024-04-01",
            "MENSAL",
            "NAO_PERMITE",
            Optional.empty(),
            Optional.empty(),
            Optional.empty(),
            Optional.of("50"),
            Optional.empty(),
            Optional.empty());
    assertEquals(
        "{\"vinculo\":{\"contrato\":\"63100862\",\"devedor\":{\"cpf\":\"12345678909\","
            + "\"nome\":\"Fulano de Tal\"}},\"calendario\":{\"dataInicial\":\"2024-04-01\","
            + "\"periodicidade\":\"MENSAL\"},\"valor\":{\"valorMinimoRecebedor\":\"50.00\"},"
            + "\"politicaRetentativa\":\"NAO_PERMITE\"}",
        PixAutomatic.buildRecurrence(fields));
  }

  @Test
  void theIdOfRecurrenceIsTrimmedInCharge() {
    String body =
        PixAutomatic.buildCharge(
            new PixAutomatic.RecurringChargeInput(
                " " + ID + " ",
                "106.07",
                "2024-04-15",
                "012682",
                "CORRENTE",
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals(
        "{\"idRec\":\""
            + ID
            + "\",\"calendario\":{\"dataDeVencimento\":\"2024-04-15\"},"
            + "\"valor\":{\"original\":\"106.07\"},\"ajusteDiaUtil\":true,"
            + "\"recebedor\":{\"conta\":\"012682\",\"tipoConta\":\"CORRENTE\"}}",
        body);
    assertEquals("2024-01-15", PixAutomatic.getRecurrenceInfo(" " + ID + " ").createdOn());
  }

  @Test
  void isValidRecurrenceIdNeverThrows() {
    assertTrue(PixAutomatic.isValidRecurrenceId(ID));
    assertTrue(PixAutomatic.isValidRecurrenceId(" " + ID + " "));
    assertFalse(PixAutomatic.isValidRecurrenceId(null));
    assertFalse(PixAutomatic.isValidRecurrenceId(BAD_DATE_ID));
    assertFalse(PixAutomatic.isValidRecurrenceId("RX1234567820240115abcdefghijk"));
    assertFalse(PixAutomatic.isValidRecurrenceId("RR1234567820240115abcdefghij"));
    assertTrue(PixAutomatic.isValidRecurrenceId(ID + "\n"));
    assertFalse(PixAutomatic.isValidRecurrenceId(" ".repeat(300) + ID));
  }

  @Test
  void theInfoOfIdSaysWhetherItAllowsRetry() {
    PixAutomatic.RecurrenceIdInfo info =
        PixAutomatic.getRecurrenceInfo("RN1234567820240115abcdefghijk");
    assertFalse(info.allowsRetry());
    assertEquals("12345678", info.ispb());
    BrasilInterfaceException error = refused(() -> PixAutomatic.getRecurrenceInfo(BAD_DATE_ID));
    assertEquals(ErrorKind.INVALID_INPUT, error.getKind());
    assertEquals("pixAutomatic.R1", error.getRule());
  }

  @Test
  void recurrenceNamesTheFieldThatIsWrong() {
    assertEquals(
        Optional.of("fields"), refused(() -> PixAutomatic.buildRecurrence(null)).getField());
    BrasilInterfaceException missing =
        refused(
            () ->
                PixAutomatic.buildRecurrence(
                    new PixAutomatic.RecurrenceInput(
                        null,
                        null,
                        null,
                        null,
                        null,
                        null,
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(Optional.of("contract"), missing.getField());
    assertEquals("pixAutomatic.R3", missing.getRule());
    assertEquals(
        "pixAutomatic.R4",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        new PixAutomatic.RecurrenceInput(
                            "63100862",
                            "123",
                            "Fulano",
                            "2024-04-01",
                            "MENSAL",
                            "NAO_PERMITE",
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R4",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        new PixAutomatic.RecurrenceInput(
                            "c".repeat(36),
                            "12345678909",
                            "Fulano",
                            "2024-04-01",
                            "MENSAL",
                            "NAO_PERMITE",
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R4",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        new PixAutomatic.RecurrenceInput(
                            "63100862",
                            "12345678909",
                            "Fulano\tde",
                            "2024-04-01",
                            "MENSAL",
                            "NAO_PERMITE",
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        Optional.of("startDate"),
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        new PixAutomatic.RecurrenceInput(
                            "63100862",
                            "12345678909",
                            "Fulano",
                            "2024-02-30",
                            "MENSAL",
                            "NAO_PERMITE",
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getField());
    assertEquals(
        "pixAutomatic.R5",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        new PixAutomatic.RecurrenceInput(
                            "63100862",
                            "12345678909",
                            "Fulano",
                            "2024-04-01",
                            "DIARIO",
                            "NAO_PERMITE",
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R5",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        new PixAutomatic.RecurrenceInput(
                            "63100862",
                            "12345678909",
                            "Fulano",
                            "2024-04-01",
                            "MENSAL",
                            "NUNCA",
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R6",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.of("2024-03-31"),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R6",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.of("2024-02-31"),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R4",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.empty(),
                            Optional.of("d".repeat(36)),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R7",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.empty(),
                            Optional.empty(),
                            Optional.of("0.00"),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty())))
            .getRule());
    BrasilInterfaceException both =
        refused(
            () ->
                PixAutomatic.buildRecurrence(
                    recurrence(
                        Optional.empty(),
                        Optional.empty(),
                        Optional.of("35.00"),
                        Optional.of("50"),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(Optional.of("minimumAmount"), both.getField());
    assertEquals("pixAutomatic.R7", both.getRule());
    assertEquals(
        "pixAutomatic.R8",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.of("01x"),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R8",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.of("9007199254740992"),
                            Optional.empty())))
            .getRule());
    assertEquals(
        "pixAutomatic.R8",
        refused(
                () ->
                    PixAutomatic.buildRecurrence(
                        recurrence(
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.empty(),
                            Optional.of(" " + ID + " "))))
            .getRule());
  }

  @Test
  void recurrenceWithFixedAmountLocationAndTxid() {
    String body =
        PixAutomatic.buildRecurrence(
            recurrence(
                Optional.of("2025-04-01"),
                Optional.of("Streaming"),
                Optional.of("35.00"),
                Optional.empty(),
                Optional.of("0000000000000108"),
                Optional.of("33beb661beda44a8928fef47dbeb2dc5")));
    assertTrue(body.contains("\"valor\":{\"valorRec\":\"35.00\"}"));
    assertTrue(body.contains("\"loc\":108,"));
    assertTrue(body.contains("\"dataFinal\":\"2025-04-01\""));
    assertTrue(body.contains("\"objeto\":\"Streaming\""));
    assertTrue(
        body.endsWith(
            "\"ativacao\":{\"dadosJornada\":{\"txid\":\"33beb661beda44a8928fef47dbeb2dc5\"}}}"));
    assertEquals(
        "{\"vinculo\":{\"contrato\":\"63100862\",\"devedor\":"
            + "{\"cpf\":\"12345678909\",\"nome\":\"Fulano de Tal\"}},"
            + "\"calendario\":{\"dataInicial\":\"2024-04-01\",\"periodicidade\":\"MENSAL\"},"
            + "\"politicaRetentativa\":\"NAO_PERMITE\",\"loc\":0}",
        PixAutomatic.buildRecurrence(
            recurrence(
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.of("0"),
                Optional.empty())));
  }

  private static BrasilInterfaceException refused(Executable call) {
    return assertThrows(BrasilInterfaceException.class, call);
  }
}
