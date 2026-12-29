package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class PixAutomaticNoticeTest {
  private static final String ID = "RR1234567820240115abcdefghijk";

  @Test
  void rejectionSaysWhy() {
    String body =
        "{\"recs\":[{\"idRec\":\""
            + ID
            + "\",\"status\":\"REJEITADA\",\"encerramento\":"
            + "{\"rejeicao\":{\"codigo\":\"AP13\",\"descricao\":\"Rejeitada pelo pagador\"}}}]}";
    assertEquals(
        List.of(
            new PixAutomatic.RecurrenceNotice(
                ID, "REJEITADA", Optional.of("AP13"), Optional.of("Rejeitada pelo pagador"))),
        PixAutomatic.getRecurrences(body));
  }

  @Test
  void noticeReasonComesFromTheCancellationWithoutRejection() {
    String body =
        "{\"recs\":[{\"idRec\":\""
            + ID
            + "\",\"status\":\"CANCELADA\",\"encerramento\":"
            + "{\"rejeicao\":{},"
            + "\"cancelamento\":{\"codigo\":\"AP02\",\"descricao\":\"Cancelada\"}}}]}";
    assertEquals(Optional.of("AP02"), PixAutomatic.getRecurrences(body).get(0).reasonCode());
    String none = "{\"recs\":[{\"idRec\":\"" + ID + "\",\"status\":\"APROVADA\"}]}";
    assertEquals(Optional.empty(), PixAutomatic.getRecurrences(none).get(0).reason());
  }

  @Test
  void noticeBodyThatIsWrongIsRefused() {
    assertEquals("pixAutomatic.R15", refused(() -> PixAutomatic.getRecurrences("{}")).getRule());
    assertEquals(
        "pixAutomatic.R15",
        refused(() -> PixAutomatic.getRecurrences("{\"recs\":\"x\"}")).getRule());
    assertEquals("pixAutomatic.R14", refused(() -> PixAutomatic.getRecurrences("[]")).getRule());
    assertEquals(
        "pixAutomatic.R14",
        refused(() -> PixAutomatic.getRecurrences("{\"recs\":[{\"status\":\"A\"}]}")).getRule());
    assertEquals(
        "pixAutomatic.R14",
        refused(
                () ->
                    PixAutomatic.getRecurrences(
                        "{\"recs\":[{\"idRec\":\"x\",\"status\":\"A\",\"encerramento\":5}]}"))
            .getRule());
    assertEquals(
        "pixAutomatic.R14",
        refused(
                () ->
                    PixAutomatic.getRecurrences(
                        "{\"recs\":[{\"idRec\":\"x\",\"status\":\"A\","
                            + "\"encerramento\":{\"rejeicao\":{\"codigo\":1}}}]}"))
            .getRule());
  }

  @Test
  void chargeNoticeBodyThatIsWrongIsRefused() {
    assertEquals("pixAutomatic.R16", refused(() -> PixAutomatic.getCharges("{}")).getRule());
    assertEquals(
        "pixAutomatic.R14",
        refused(
                () ->
                    PixAutomatic.getCharges(
                        "{\"cobsr\":[{\"idRec\":\"x\",\"txid\":\"t\",\"status\":\"A\","
                            + "\"valor\":{\"original\":\"1\"}}]}"))
            .getRule());
    assertEquals(
        "pixAutomatic.R14",
        refused(() -> PixAutomatic.getCharges("{\"cobsr\":[{\"idRec\":\"x\",\"status\":\"A\"}]}"))
            .getRule());
    assertEquals(
        "pixAutomatic.R14",
        refused(
                () ->
                    PixAutomatic.getCharges(
                        "{\"cobsr\":[{\"idRec\":\"x\",\"txid\":\"t\",\"status\":\"A\","
                            + "\"valor\":[]}]}"))
            .getRule());
    List<PixAutomatic.RecurringChargeNotice> notices =
        PixAutomatic.getCharges(
            "{\"cobsr\":[{\"idRec\":\""
                + ID
                + "\",\"txid\":\"t\",\"status\":\"ATIVA\",\"valor\":{\"original\":\"100.00\"}}]}");
    assertEquals(Optional.of("100.00"), notices.get(0).amount());
    assertEquals(Optional.empty(), notices.get(0).reason());
  }

  private static BrasilInterfaceException refused(Executable call) {
    return assertThrows(BrasilInterfaceException.class, call);
  }
}
