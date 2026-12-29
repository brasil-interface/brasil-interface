package br.com.brasilinterface;

import static br.com.brasilinterface.PixFields.money;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import org.jspecify.annotations.Nullable;

/**
 * The Pix notifications the PSP sends to your webhook, and the body that asks for a refund
 * (pixPayment.R1 to R8). The library receives and sends nothing: the server and the HTTP client are
 * yours.
 */
public final class PixPayment {
  private PixPayment() {}

  /**
   * The fields {@link #buildRefund} takes, all text. Use an empty Optional for a field left out.
   *
   * @param amount the amount in reais to give back, such as {@code 7.89} (R2)
   * @param nature {@code ORIGINAL} or {@code RETIRADA} (R3). Without it, the PSP takes {@code
   *     ORIGINAL}.
   * @param description the text shown to the payer, up to 140 characters (R4)
   */
  public record RefundInput(
      @Nullable String amount, Optional<String> nature, Optional<String> description) {}

  /**
   * A received Pix.
   *
   * @param endToEndId the end-to-end id, unique for each Pix
   * @param amount the amount in reais, such as {@code 110.00}
   * @param paidAt when it was paid, as the PSP writes it
   * @param txid the txid of the charge it pays, if any
   * @param receiver the Pix key that received
   * @param message the text the payer wrote
   */
  public record PixPaymentInfo(
      String endToEndId,
      String amount,
      String paidAt,
      Optional<String> txid,
      Optional<String> receiver,
      Optional<String> message) {}

  /**
   * A refund of a received Pix.
   *
   * @param endToEndId the end-to-end id of the Pix
   * @param refundId the id the receiver gave the refund
   * @param returnId the id of the refund in the Pix system ({@code rtrId})
   * @param amount the amount in reais
   * @param status {@code EM_PROCESSAMENTO}, {@code DEVOLVIDO}, {@code NAO_REALIZADO}, or a status
   *     the API adds later
   * @param nature {@code ORIGINAL} or {@code RETIRADA}
   * @param requestedAt when it was asked, if the PSP wrote it
   * @param settledAt when it was settled, if it was
   * @param reason why it was refused, if it was
   */
  public record PixRefundInfo(
      String endToEndId,
      String refundId,
      String returnId,
      String amount,
      String status,
      String nature,
      Optional<String> requestedAt,
      Optional<String> settledAt,
      Optional<String> reason) {}

  /**
   * A charge that changed.
   *
   * @param type {@code immediate} or {@code due}
   * @param txid the txid of the charge
   * @param status {@code ATIVA}, {@code CONCLUIDA} and others, as the PSP writes it
   * @param amount the original amount in reais, if the notice has it
   * @param pixCode the Pix code to copy and paste, if the notice has it
   */
  public record PixChargeNotice(
      String type, String txid, String status, Optional<String> amount, Optional<String> pixCode) {}

  /**
   * Builds the JSON body that asks for a refund, for {@code PUT /pix/{e2eid}/devolucao/{id}} of the
   * Pix API (R1). It sends nothing. Throws {@link BrasilInterfaceException} ({@code
   * INVALID_ARGUMENT}) for the first field that is wrong, or for a null record.
   */
  public static String buildRefund(@Nullable RefundInput fields) {
    String fn = "pixPayment.buildRefund";
    PixFields read = new PixFields(fn, "pixPayment.R1", null);
    if (fields == null) {
      throw read.notRecord();
    }
    long amount =
        read.positive("amount", "pixPayment.R2", read.required("amount", fields.amount()));
    String body = "{\"valor\":" + money(amount);
    if (fields.nature().isPresent()) {
      String nature =
          read.choice(
              "nature", "pixPayment.R3", List.of("ORIGINAL", "RETIRADA"), fields.nature().get());
      body += ",\"natureza\":\"" + nature + "\"";
    }
    if (fields.description().isPresent()) {
      body +=
          ",\"descricao\":"
              + read.text("description", "pixPayment.R4", 140, fields.description().get());
    }
    return body + "}";
  }

  /**
   * The payments of a notification, in order (R6). A notification does not prove the payment:
   * confirm the sender or ask the PSP. Throws {@link BrasilInterfaceException} ({@code
   * INVALID_INPUT}) for a body that is not the JSON of a Pix notification.
   */
  public static List<PixPaymentInfo> getPayments(@Nullable String body) {
    PixBody read = new PixBody("pixPayment.getPayments", "pixPayment.R5");
    List<Map<?, ?>> items =
        read.list(read.parse(body), "pix", "pixPayment.R6")
            .orElseThrow(() -> read.bad("pix", "pixPayment.R6"));
    List<PixPaymentInfo> out = new ArrayList<>();
    for (Map<?, ?> pix : items) {
      out.add(
          new PixPaymentInfo(
              read.text(pix, "endToEndId"),
              read.amount(pix, "valor"),
              read.text(pix, "horario"),
              read.optional(pix, "txid"),
              read.optional(pix, "chave"),
              read.optional(pix, "infoPagador")));
    }
    return out;
  }

  /**
   * The refunds of every payment of a notification, in order (R7). The errors are those of {@link
   * #getPayments}.
   */
  public static List<PixRefundInfo> getRefunds(@Nullable String body) {
    PixBody read = new PixBody("pixPayment.getRefunds", "pixPayment.R5");
    List<Map<?, ?>> items =
        read.list(read.parse(body), "pix", "pixPayment.R7")
            .orElseThrow(() -> read.bad("pix", "pixPayment.R7"));
    List<PixRefundInfo> out = new ArrayList<>();
    for (Map<?, ?> pix : items) {
      String endToEndId = read.text(pix, "endToEndId");
      for (Map<?, ?> refund : read.list(pix, "devolucoes").orElse(List.of())) {
        Map<?, ?> times = read.object(refund.get("horario"), "horario");
        out.add(
            new PixRefundInfo(
                endToEndId,
                read.text(refund, "id"),
                read.text(refund, "rtrId"),
                read.amount(refund, "valor"),
                read.text(refund, "status"),
                read.optional(refund, "natureza").orElse("ORIGINAL"),
                read.optional(times, "solicitacao"),
                read.optional(times, "liquidacao"),
                read.optional(refund, "motivo")));
      }
    }
    return out;
  }

  /**
   * The charges of a charge notification: the immediate ones, then the ones with a due date (R8).
   * Throws {@link BrasilInterfaceException} ({@code INVALID_INPUT}) for a body with neither list.
   */
  public static List<PixChargeNotice> getCharges(@Nullable String body) {
    PixBody read = new PixBody("pixPayment.getCharges", "pixPayment.R5");
    Map<?, ?> node = read.parse(body);
    Optional<List<Map<?, ?>>> immediate = read.list(node, "cobs", "pixPayment.R8");
    Optional<List<Map<?, ?>>> due = read.list(node, "cobsv", "pixPayment.R8");
    if (immediate.isEmpty() && due.isEmpty()) {
      throw read.bad("cobs", "pixPayment.R8");
    }
    List<PixChargeNotice> out = new ArrayList<>();
    addCharges(read, out, "immediate", immediate.orElse(List.of()));
    addCharges(read, out, "due", due.orElse(List.of()));
    return out;
  }

  private static void addCharges(
      PixBody read, List<PixChargeNotice> out, String type, List<Map<?, ?>> charges) {
    for (Map<?, ?> charge : charges) {
      String txid = read.text(charge, "txid");
      String status = read.text(charge, "status");
      Optional<String> amount = read.optionalAmount(read.child(charge, "valor"), "original");
      out.add(
          new PixChargeNotice(type, txid, status, amount, read.optional(charge, "pixCopiaECola")));
    }
  }
}
