package br.com.brasilinterface;

import static br.com.brasilinterface.PixFields.money;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * The bodies of Pix Automatico recurrences and their charges, and the notifications the PSP sends
 * about them (pixAutomatic.R1 to R16). The library sends and receives nothing.
 */
public final class PixAutomatic {
  private static final Pattern ID =
      Pattern.compile("R([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}"); // R1
  private static final Pattern TIME =
      Pattern.compile(
          "([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]"
              + "(?:\\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])");
  private static final Pattern ISPB = Pattern.compile("[0-9A-Z]{8}");
  private static final Pattern LOCATION = Pattern.compile("[0-9]{1,16}");
  private static final long MAX_LOCATION = 9_007_199_254_740_991L;
  private static final List<String> FREQUENCIES =
      List.of("SEMANAL", "MENSAL", "TRIMESTRAL", "SEMESTRAL", "ANUAL");
  private static final List<String> POLICIES = List.of("NAO_PERMITE", "PERMITE_3R_7D");
  private static final List<String> ACCOUNT_TYPES = List.of("CORRENTE", "POUPANCA", "PAGAMENTO");

  private PixAutomatic() {}

  /**
   * What a recurrence id says.
   *
   * @param allowsRetry whether a charge can be tried again after its due date
   * @param ispb the ISPB of the institution that created it
   * @param createdOn the day it was created, {@code YYYY-MM-DD}
   */
  public record RecurrenceIdInfo(boolean allowsRetry, String ispb, String createdOn) {}

  /**
   * The fields {@link #buildRecurrence} takes, all text. Use an empty Optional for a field left
   * out.
   *
   * @param contract the number of the contract, up to 35 characters (R4)
   * @param payerTaxId the CPF or CNPJ of the payer, masked or not (R4)
   * @param payerName the name of the payer, up to 140 characters (R4)
   * @param startDate the first day, {@code YYYY-MM-DD} (R6)
   * @param frequency {@code SEMANAL}, {@code MENSAL}, {@code TRIMESTRAL}, {@code SEMESTRAL} or
   *     {@code ANUAL} (R5)
   * @param retryPolicy {@code NAO_PERMITE} or {@code PERMITE_3R_7D} (R5)
   * @param endDate the last day (R6). Without it, there is no end.
   * @param description what is charged, up to 35 characters (R4)
   * @param amount the fixed amount in reais (R7)
   * @param minimumAmount when the amount varies, the lowest maximum the payer can set (R7)
   * @param location the number of the location, to show a QR code (R8)
   * @param txid the txid of the charge that is paid when the payer authorises (R8)
   */
  public record RecurrenceInput(
      @Nullable String contract,
      @Nullable String payerTaxId,
      @Nullable String payerName,
      @Nullable String startDate,
      @Nullable String frequency,
      @Nullable String retryPolicy,
      Optional<String> endDate,
      Optional<String> description,
      Optional<String> amount,
      Optional<String> minimumAmount,
      Optional<String> location,
      Optional<String> txid) {}

  /**
   * The fields {@link #buildConfirmation} takes, all text. Use an empty Optional for a field left
   * out.
   *
   * @param recurrenceId the recurrence id (R9)
   * @param expiresAt when the request expires, such as {@code 2026-01-31T23:59:59-03:00} (R10)
   * @param payerTaxId the CPF or CNPJ of the payer, masked or not (R11)
   * @param ispb the ISPB of the PSP of the payer (R11)
   * @param account the account of the payer (R11)
   * @param branch the branch of the payer (R11)
   */
  public record ConfirmationInput(
      @Nullable String recurrenceId,
      @Nullable String expiresAt,
      @Nullable String payerTaxId,
      @Nullable String ispb,
      @Nullable String account,
      Optional<String> branch) {}

  /**
   * The fields {@link #buildCharge} takes, all text. Use an empty Optional for a field left out.
   *
   * @param recurrenceId the recurrence id (R9)
   * @param amount the amount in reais (R7)
   * @param dueDate the due date, {@code YYYY-MM-DD} (R6)
   * @param account the account that receives (R11)
   * @param accountType {@code CORRENTE}, {@code POUPANCA} or {@code PAGAMENTO} (R12)
   * @param branch the branch that receives (R11)
   * @param adjustToBusinessDay {@code true} or {@code false}: move the due date to a business day
   *     (R13). Without it, {@code true}.
   * @param message the text shown to the payer, up to 140 characters (R4)
   */
  public record RecurringChargeInput(
      @Nullable String recurrenceId,
      @Nullable String amount,
      @Nullable String dueDate,
      @Nullable String account,
      @Nullable String accountType,
      Optional<String> branch,
      Optional<String> adjustToBusinessDay,
      Optional<String> message) {}

  /**
   * A recurrence that changed.
   *
   * @param recurrenceId the recurrence id
   * @param status {@code CRIADA}, {@code APROVADA}, {@code REJEITADA}, {@code EXPIRADA}, {@code
   *     CANCELADA}, or a status the API adds later
   * @param reasonCode the code of the rejection or cancellation, if any
   * @param reason the text of the rejection or cancellation, if any
   */
  public record RecurrenceNotice(
      String recurrenceId, String status, Optional<String> reasonCode, Optional<String> reason) {}

  /**
   * A recurring charge that changed.
   *
   * @param recurrenceId the recurrence id
   * @param txid the txid of the charge
   * @param status the status, as the PSP writes it
   * @param amount the original amount in reais, if the notice has it
   * @param reasonCode the code of the rejection or cancellation, if any
   * @param reason the text of the rejection or cancellation, if any
   */
  public record RecurringChargeNotice(
      String recurrenceId,
      String txid,
      String status,
      Optional<String> amount,
      Optional<String> reasonCode,
      Optional<String> reason) {}

  /**
   * Whether the value is a well-formed recurrence id, {@code idRec} (R1). Never throws because of
   * the value.
   */
  public static boolean isValidRecurrenceId(@Nullable String value) {
    return recurrenceId(value).isPresent();
  }

  /**
   * What a recurrence id says: whether it allows a retry, the ISPB and the creation date (R2).
   * Throws {@link BrasilInterfaceException} ({@code INVALID_INPUT}) for an id that {@link
   * #isValidRecurrenceId} refuses.
   */
  public static RecurrenceIdInfo getRecurrenceInfo(@Nullable String value) {
    String id =
        recurrenceId(value)
            .orElseThrow(
                () ->
                    new BrasilInterfaceException(
                        ErrorKind.INVALID_INPUT,
                        "pixAutomatic.getRecurrenceInfo",
                        "pixAutomatic.R1",
                        "pixAutomatic.getRecurrenceInfo: not a recurrence id"));
    return new RecurrenceIdInfo(
        id.charAt(1) == 'R',
        id.substring(2, 10),
        id.substring(10, 14) + "-" + id.substring(14, 16) + "-" + id.substring(16, 18));
  }

  /**
   * Builds the JSON body that creates a recurrence, for {@code POST /rec} of the Pix API (R3). It
   * sends nothing. Throws {@link BrasilInterfaceException} ({@code INVALID_ARGUMENT}) for the first
   * field that is wrong, or for a null record.
   */
  public static String buildRecurrence(@Nullable RecurrenceInput fields) {
    String fn = "pixAutomatic.buildRecurrence";
    Reader read = new Reader(fn);
    if (fields == null) {
      throw read.notRecord();
    }
    final String contract =
        read.text("contract", "pixAutomatic.R4", 35, read.required("contract", fields.contract()));
    final String document =
        read.document(read.required("payerTaxId", fields.payerTaxId()), "pixAutomatic.R4");
    final String name =
        read.text(
            "payerName", "pixAutomatic.R4", 140, read.required("payerName", fields.payerName()));
    final String start = read.day("startDate", read.required("startDate", fields.startDate()));
    final String frequency =
        read.choice(
            "frequency",
            "pixAutomatic.R5",
            FREQUENCIES,
            read.required("frequency", fields.frequency()));
    final String policy =
        read.choice(
            "retryPolicy",
            "pixAutomatic.R5",
            POLICIES,
            read.required("retryPolicy", fields.retryPolicy()));
    String end = "";
    if (fields.endDate().isPresent()) {
      String last = read.day("endDate", fields.endDate().get());
      if (last.compareTo(start) < 0) {
        throw read.bad("endDate", "pixAutomatic.R6");
      }
      end = "\"dataFinal\":\"" + last + "\",";
    }
    String object =
        fields.description().isPresent()
            ? ",\"objeto\":"
                + read.text("description", "pixAutomatic.R4", 35, fields.description().get())
            : "";
    String value = read.value(fields.amount(), fields.minimumAmount());
    String loc = "";
    if (fields.location().isPresent()) {
      String location = fields.location().get();
      if (!LOCATION.matcher(location).matches() || Long.parseLong(location) > MAX_LOCATION) {
        throw read.bad("location", "pixAutomatic.R8");
      }
      loc = ",\"loc\":" + Long.parseLong(location);
    }
    String journey = "";
    if (fields.txid().isPresent()) {
      String txid = fields.txid().get();
      if (!(PixCharge.isValidTxid(txid) && Normalise.trim(txid).equals(txid))) {
        throw read.bad("txid", "pixAutomatic.R8");
      }
      journey = ",\"ativacao\":{\"dadosJornada\":{\"txid\":\"" + txid + "\"}}";
    }
    String link =
        "\"vinculo\":{\"contrato\":"
            + contract
            + ",\"devedor\":{"
            + document
            + ",\"nome\":"
            + name
            + "}"
            + object
            + "}";
    String calendar =
        "\"calendario\":{\"dataInicial\":\""
            + start
            + "\","
            + end
            + "\"periodicidade\":\""
            + frequency
            + "\"}";
    return "{"
        + link
        + ","
        + calendar
        + value
        + ",\"politicaRetentativa\":\""
        + policy
        + "\""
        + loc
        + journey
        + "}";
  }

  /**
   * Builds the JSON body that asks the payer to confirm a recurrence, for {@code POST /solicrec} of
   * the Pix API (R3). It sends nothing. The errors are those of {@link #buildRecurrence}.
   */
  public static String buildConfirmation(@Nullable ConfirmationInput fields) {
    String fn = "pixAutomatic.buildConfirmation";
    Reader read = new Reader(fn);
    if (fields == null) {
      throw read.notRecord();
    }
    String id = read.id(fields.recurrenceId());
    String expiresAt = read.required("expiresAt", fields.expiresAt());
    Matcher time = TIME.matcher(expiresAt);
    if (!time.matches() || IsoDate.parseDay(time.group(1)).isEmpty()) {
      throw read.bad("expiresAt", "pixAutomatic.R10");
    }
    final String document =
        read.document(read.required("payerTaxId", fields.payerTaxId()), "pixAutomatic.R11");
    String ispb = read.required("ispb", fields.ispb());
    if (!ISPB.matcher(ispb).matches()) {
      throw read.bad("ispb", "pixAutomatic.R11");
    }
    String account = read.account(fields.account());
    String payer =
        read.member("agencia", "branch", "pixAutomatic.R11", 4, fields.branch())
            + account
            + ","
            + document;
    String calendar = "\"calendario\":{\"dataExpiracaoSolicitacao\":\"" + expiresAt + "\"}";
    return "{"
        + id
        + ","
        + calendar
        + ",\"destinatario\":{"
        + payer
        + ",\"ispbParticipante\":\""
        + ispb
        + "\"}}";
  }

  /**
   * Builds the JSON body of a charge of a recurrence, for {@code PUT /cobr/{txid}} or {@code POST
   * /cobr} of the Pix API (R3). It sends nothing. The errors are those of {@link #buildRecurrence}.
   */
  public static String buildCharge(@Nullable RecurringChargeInput fields) {
    String fn = "pixAutomatic.buildCharge";
    Reader read = new Reader(fn);
    if (fields == null) {
      throw read.notRecord();
    }
    String id = read.id(fields.recurrenceId());
    long cents =
        read.positive("amount", "pixAutomatic.R7", read.required("amount", fields.amount()));
    String dueDate = read.day("dueDate", read.required("dueDate", fields.dueDate()));
    String account = read.account(fields.account());
    String type =
        read.choice(
            "accountType",
            "pixAutomatic.R12",
            ACCOUNT_TYPES,
            read.required("accountType", fields.accountType()));
    String branch = read.member("agencia", "branch", "pixAutomatic.R11", 4, fields.branch());
    String adjust =
        read.choice(
            "adjustToBusinessDay",
            "pixAutomatic.R13",
            List.of("true", "false"),
            fields.adjustToBusinessDay().orElse("true"));
    String message =
        read.member("infoAdicional", "message", "pixAutomatic.R4", 140, fields.message());
    return "{"
        + id
        + ","
        + message
        + "\"calendario\":{\"dataDeVencimento\":\""
        + dueDate
        + "\"},\"valor\":{\"original\":"
        + money(cents)
        + "},"
        + "\"ajusteDiaUtil\":"
        + adjust
        + ",\"recebedor\":{"
        + branch
        + account
        + ",\"tipoConta\":\""
        + type
        + "\"}}";
  }

  /**
   * The recurrences of a notification, in order (R15). Throws {@link BrasilInterfaceException}
   * ({@code INVALID_INPUT}) for a body that is not the JSON of a recurrence notification.
   */
  public static List<RecurrenceNotice> getRecurrences(@Nullable String body) {
    PixBody read = new PixBody("pixAutomatic.getRecurrences", "pixAutomatic.R14");
    List<Map<?, ?>> items =
        read.list(read.parse(body), "recs", "pixAutomatic.R15")
            .orElseThrow(() -> read.bad("recs", "pixAutomatic.R15"));
    List<RecurrenceNotice> out = new ArrayList<>();
    for (Map<?, ?> item : items) {
      out.add(notice(read, item));
    }
    return out;
  }

  /**
   * The recurring charges of a notification, in order (R16). The errors are those of {@link
   * #getRecurrences}.
   */
  public static List<RecurringChargeNotice> getCharges(@Nullable String body) {
    PixBody read = new PixBody("pixAutomatic.getCharges", "pixAutomatic.R14");
    List<Map<?, ?>> items =
        read.list(read.parse(body), "cobsr", "pixAutomatic.R16")
            .orElseThrow(() -> read.bad("cobsr", "pixAutomatic.R16"));
    List<RecurringChargeNotice> out = new ArrayList<>();
    for (Map<?, ?> item : items) {
      RecurrenceNotice base = notice(read, item);
      String txid = read.text(item, "txid");
      Optional<String> amount = read.optionalAmount(read.child(item, "valor"), "original");
      out.add(
          new RecurringChargeNotice(
              base.recurrenceId(), txid, base.status(), amount, base.reasonCode(), base.reason()));
    }
    return out;
  }

  /** The id when it is well formed (R1), with its trimmed text. */
  private static Optional<String> recurrenceId(@Nullable String value) {
    Optional<String> bounded = Normalise.bounded(value);
    if (bounded.isEmpty()) {
      return Optional.empty();
    }
    String id = bounded.get();
    Matcher match = ID.matcher(id);
    if (!match.matches()) {
      return Optional.empty();
    }
    String day = match.group(3) + "-" + match.group(4) + "-" + match.group(5);
    return IsoDate.parseDay(day).isPresent() ? Optional.of(id) : Optional.empty();
  }

  /** The fields both notices have (R14). The reason is the rejection, or else the cancellation. */
  private static RecurrenceNotice notice(PixBody read, Map<?, ?> node) {
    Map<?, ?> end = read.child(node, "encerramento");
    Map<?, ?> rejection = read.child(end, "rejeicao");
    Map<?, ?> why = rejection.isEmpty() ? read.child(end, "cancelamento") : rejection;
    return new RecurrenceNotice(
        read.text(node, "idRec"),
        read.text(node, "status"),
        read.optional(why, "codigo"),
        read.optional(why, "descricao"));
  }

  /** The reader of the request bodies of a recurrence, a confirmation and a charge (R3). */
  private static final class Reader extends PixFields {
    Reader(String fn) {
      super(fn, "pixAutomatic.R3", null);
    }

    /** A day that exists, {@code YYYY-MM-DD} (R6). */
    String day(String field, String text) {
      if (IsoDate.parseDay(text).isEmpty()) {
        throw bad(field, "pixAutomatic.R6");
      }
      return text;
    }

    /** The {@code idRec} member, with the id trimmed (R9). */
    String id(@Nullable String value) {
      String id = Normalise.trim(required("recurrenceId", value));
      if (!isValidRecurrenceId(id)) {
        throw bad("recurrenceId", "pixAutomatic.R9");
      }
      return "\"idRec\":\"" + id + "\"";
    }

    /** The {@code conta} member of the account (R11). */
    String account(@Nullable String value) {
      return "\"conta\":" + text("account", "pixAutomatic.R11", 20, required("account", value));
    }

    /** The {@code valor} object of a recurrence, with a leading comma, or empty (R7). */
    String value(Optional<String> fixed, Optional<String> floor) {
      Optional<Long> amount = fixed.map(text -> positive("amount", "pixAutomatic.R7", text));
      if (floor.isEmpty()) {
        return amount.map(cents -> ",\"valor\":{\"valorRec\":" + money(cents) + "}").orElse("");
      }
      long minimum = positive("minimumAmount", "pixAutomatic.R7", floor.get());
      if (amount.isPresent()) {
        throw bad("minimumAmount", "pixAutomatic.R7");
      }
      return ",\"valor\":{\"valorMinimoRecebedor\":" + money(minimum) + "}";
    }
  }
}
