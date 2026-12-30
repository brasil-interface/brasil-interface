package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class PixPaymentTest {
  private static final String RECEIVER = "cobranca@example.com";
  private static final String E2E = "E12345678202009091221abcdef12345";
  private static final String PAID =
      "\"valor\":\"110.00\",\"horario\":\"2020-09-09T20:15:00.358Z\"";
  private static final String PIX = "{\"endToEndId\":\"" + E2E + "\"," + PAID + "}";
  private static final String REFUND =
      "{\"id\":\"1\",\"rtrId\":\"D12345678202009091221abcdf098765\",\"valor\":\"10.00\","
          + "\"horario\":{\"solicitacao\":\"2020-09-09T20:15:00.358Z\"},"
          + "\"status\":\"EM_PROCESSAMENTO\"}";

  private static PixPayment.RefundInput refund(String amount, Optional<String> nature) {
    return new PixPayment.RefundInput(amount, nature, Optional.empty());
  }

  @Test
  void refundIsJsonThatReadsBack() {
    PixPayment.RefundInput fields =
        new PixPayment.RefundInput("7.9", Optional.empty(), Optional.of("Troco \"devolvido\" \\"));
    assertEquals(
        "{\"valor\":\"7.90\",\"descricao\":\"Troco \\\"devolvido\\\" \\\\\"}",
        PixPayment.buildRefund(fields));
  }

  @Test
  void halfOfSurrogatePairIsNotText() {
    PixPayment.RefundInput fields =
        new PixPayment.RefundInput("1.00", Optional.empty(), Optional.of("a\uD800"));
    BrasilInterfaceException error =
        assertThrows(BrasilInterfaceException.class, () -> PixPayment.buildRefund(fields));
    assertEquals("pixPayment.R1", error.getRule());
    assertEquals(Optional.of("description"), error.getField());
  }

  @Test
  void refundTakesTheNatureWhenItIsGiven() {
    assertEquals(
        "{\"valor\":\"7.89\",\"natureza\":\"RETIRADA\"}",
        PixPayment.buildRefund(refund("7.89", Optional.of("RETIRADA"))));
  }

  @Test
  void paymentAndItsRefundsComeFromTheSameBody() {
    String body =
        "{\"pix\":["
            + PIX
            + ",{\"endToEndId\":\""
            + E2E
            + "\","
            + PAID
            + ",\"devolucoes\":["
            + REFUND
            + "]}]}";
    assertEquals(2, PixPayment.getPayments(body).size());
    List<PixPayment.PixRefundInfo> refunds = PixPayment.getRefunds(body);
    assertEquals(1, refunds.size());
    assertEquals(E2E, refunds.get(0).endToEndId());
    assertEquals("1", refunds.get(0).refundId());
    assertEquals("ORIGINAL", refunds.get(0).nature());
    assertEquals(Optional.empty(), refunds.get(0).settledAt());
  }

  @Test
  void builtChargeIsNotNotification() {
    String body =
        PixCharge.buildImmediate(
            new PixCharge.ImmediateChargeInput(
                RECEIVER,
                "1.00",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    BrasilInterfaceException error = refused(() -> PixPayment.getPayments(body));
    assertEquals(ErrorKind.INVALID_INPUT, error.getKind());
    assertEquals("pixPayment.R6", error.getRule());
  }

  @Test
  void refundNamesTheFieldThatIsWrong() {
    BrasilInterfaceException none = refused(() -> PixPayment.buildRefund(null));
    assertEquals(Optional.of("fields"), none.getField());
    assertEquals("pixPayment.R1", none.getRule());

    BrasilInterfaceException missing =
        refused(
            () ->
                PixPayment.buildRefund(
                    new PixPayment.RefundInput(null, Optional.empty(), Optional.empty())));
    assertEquals(Optional.of("amount"), missing.getField());
    assertEquals("pixPayment.R1", missing.getRule());

    BrasilInterfaceException zero =
        refused(() -> PixPayment.buildRefund(refund("0.00", Optional.empty())));
    assertEquals("pixPayment.R2", zero.getRule());

    BrasilInterfaceException amount =
        refused(() -> PixPayment.buildRefund(refund("1.234", Optional.empty())));
    assertEquals(Optional.of("amount"), amount.getField());

    BrasilInterfaceException nature =
        refused(() -> PixPayment.buildRefund(refund("1.00", Optional.of("CANCEL"))));
    assertEquals(Optional.of("nature"), nature.getField());
    assertEquals("pixPayment.R3", nature.getRule());

    BrasilInterfaceException control =
        refused(
            () ->
                PixPayment.buildRefund(
                    new PixPayment.RefundInput(
                        "1.00", Optional.empty(), Optional.of("linha\nnova"))));
    assertEquals(Optional.of("description"), control.getField());
    assertEquals("pixPayment.R4", control.getRule());

    BrasilInterfaceException long141 =
        refused(
            () ->
                PixPayment.buildRefund(
                    new PixPayment.RefundInput(
                        "1.00", Optional.empty(), Optional.of("a".repeat(141)))));
    assertEquals("pixPayment.R4", long141.getRule());
  }

  @Test
  void bodyThatIsNotPixNotificationIsRefused() {
    assertEquals("pixPayment.R5", refused(() -> PixPayment.getPayments("[]")).getRule());
    assertEquals("pixPayment.R5", refused(() -> PixPayment.getPayments("{\"pix\":[")).getRule());
    assertEquals("pixPayment.R5", refused(() -> PixPayment.getPayments(null)).getRule());
    assertEquals("pixPayment.R6", refused(() -> PixPayment.getPayments("{}")).getRule());
    assertEquals("pixPayment.R6", refused(() -> PixPayment.getPayments("{\"pix\":5}")).getRule());
    assertEquals("pixPayment.R5", refused(() -> PixPayment.getPayments("{\"pix\":[5]}")).getRule());
    assertEquals(
        "pixPayment.R5",
        refused(() -> PixPayment.getPayments("{\"pix\":[{\"valor\":\"1.00\",\"horario\":\"x\"}]}"))
            .getRule());
    assertEquals(
        "pixPayment.R5",
        refused(
                () ->
                    PixPayment.getPayments(
                        "{\"pix\":[{\"endToEndId\":\"\",\"valor\":\"1.00\",\"horario\":\"x\"}]}"))
            .getRule());
    assertEquals(
        "pixPayment.R5",
        refused(
                () ->
                    PixPayment.getPayments(
                        "{\"pix\":[{\"endToEndId\":\"E\",\"valor\":1,\"horario\":\"x\"}]}"))
            .getRule());
    assertEquals(
        "pixPayment.R5",
        refused(
                () ->
                    PixPayment.getPayments(
                        "{\"pix\":[{\"endToEndId\":\"E\",\"valor\":\"1.0\",\"horario\":\"x\"}]}"))
            .getRule());
  }

  @Test
  void theOptionalFieldsOfPaymentAreReadWhenTheyAreThere() {
    String body =
        "{\"pix\":[{\"endToEndId\":\"E\","
            + PAID
            + ",\"txid\":\"t\",\"chave\":\"c\",\"infoPagador\":null}]}";
    PixPayment.PixPaymentInfo info = PixPayment.getPayments(body).get(0);
    assertEquals(Optional.of("t"), info.txid());
    assertEquals(Optional.of("c"), info.receiver());
    assertEquals(Optional.empty(), info.message());
    assertEquals(List.of(), PixPayment.getPayments("{\"pix\":[]}"));
  }

  @Test
  void refundIsReadWithItsTimesAndReason() {
    String refund =
        "{\"id\":\"1\",\"rtrId\":\"r\",\"valor\":\"10.00\",\"natureza\":\"RETIRADA\","
            + "\"horario\":{\"solicitacao\":\"s\",\"liquidacao\":\"l\"},"
            + "\"status\":\"NAO_REALIZADO\",\"motivo\":\"m\"}";
    String body = "{\"pix\":[{\"endToEndId\":\"E\"," + PAID + ",\"devolucoes\":[" + refund + "]}]}";
    PixPayment.PixRefundInfo info = PixPayment.getRefunds(body).get(0);
    assertEquals("RETIRADA", info.nature());
    assertEquals(Optional.of("s"), info.requestedAt());
    assertEquals(Optional.of("l"), info.settledAt());
    assertEquals(Optional.of("m"), info.reason());
  }

  @Test
  void refundsListThatIsWrongOrMissingIsRefused() {
    assertEquals("pixPayment.R7", refused(() -> PixPayment.getRefunds("{}")).getRule());
    assertEquals("pixPayment.R7", refused(() -> PixPayment.getRefunds("{\"pix\":true}")).getRule());
    assertEquals(
        "pixPayment.R5",
        refused(() -> PixPayment.getRefunds("{\"pix\":[{\"endToEndId\":\"E\",\"devolucoes\":5}]}"))
            .getRule());
    assertEquals(
        "pixPayment.R5",
        refused(
                () ->
                    PixPayment.getRefunds(
                        "{\"pix\":[{\"endToEndId\":\"E\",\"devolucoes\":[{\"id\":\"1\"}]}]}"))
            .getRule());
    assertEquals(List.of(), PixPayment.getRefunds("{\"pix\":[{\"endToEndId\":\"E\"}]}"));
  }

  @Test
  void chargeNoticeReadsBothLists() {
    String body =
        "{\"cobs\":[{\"txid\":\"t1\",\"status\":\"ATIVA\",\"valor\":{\"original\":\"37.00\"},"
            + "\"pixCopiaECola\":\"00020101\"},{\"txid\":\"t2\",\"status\":\"CONCLUIDA\"}],"
            + "\"cobsv\":[{\"txid\":\"t3\",\"status\":\"ATIVA\",\"valor\":{}}]}";
    List<PixPayment.PixChargeNotice> notices = PixPayment.getCharges(body);
    assertEquals(3, notices.size());
    assertEquals("immediate", notices.get(0).type());
    assertEquals(Optional.of("37.00"), notices.get(0).amount());
    assertEquals(Optional.empty(), notices.get(1).amount());
    assertEquals("due", notices.get(2).type());
    assertEquals(Optional.empty(), notices.get(2).pixCode());
  }

  @Test
  void chargeNoticeNeedsOneListAndItsFields() {
    assertEquals("pixPayment.R8", refused(() -> PixPayment.getCharges("{}")).getRule());
    assertEquals("pixPayment.R8", refused(() -> PixPayment.getCharges("{\"cobs\":5}")).getRule());
    assertEquals(
        "pixPayment.R5",
        refused(() -> PixPayment.getCharges("{\"cobs\":[{\"status\":\"ATIVA\"}]}")).getRule());
    assertEquals(
        "pixPayment.R5",
        refused(
                () ->
                    PixPayment.getCharges(
                        "{\"cobs\":[{\"txid\":\"t\",\"status\":\"A\","
                            + "\"valor\":{\"original\":\"1\"}}]}"))
            .getRule());
  }

  @Test
  void bodyHasUpToMillionCodePoints() {
    String start = "{\"pix\":[],\"x\":\"";
    String pair = new String(Character.toChars(0x1F600));
    String body = start + pair.repeat(1_000_000 - start.length() - 2) + "\"}";
    assertEquals(List.of(), PixPayment.getPayments(body));
    BrasilInterfaceException error = refused(() -> PixPayment.getPayments(body + " "));
    assertEquals(ErrorKind.INVALID_INPUT, error.getKind());
    assertEquals("pixPayment.R5", error.getRule());
  }

  private static BrasilInterfaceException refused(Executable call) {
    return assertThrows(BrasilInterfaceException.class, call);
  }
}
