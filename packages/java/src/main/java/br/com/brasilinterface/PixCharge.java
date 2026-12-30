package br.com.brasilinterface;

import java.math.BigDecimal;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.OptionalLong;
import java.util.Set;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * The JSON body of a Pix charge, immediate or with a due date (pixCharge.R1 to R19), and the last
 * day such a charge can be paid. It sends nothing: the address, the certificate and the credentials
 * come from the contract with the PSP.
 */
public final class PixCharge {
  private static final Pattern TXID = Pattern.compile("[0-9A-Za-z]{26,35}"); // R1
  private static final Pattern MONEY = Pattern.compile("(0|[1-9][0-9]{0,9})(\\.[0-9]{1,2})?"); // R5
  private static final Pattern SECONDS = Pattern.compile("[0-9]{1,10}");
  private static final long MAX_SECONDS = 2_147_483_647L;
  private static final Pattern DAYS = Pattern.compile("[0-9]{1,4}");
  private static final Pattern CONTROL = Pattern.compile("\\p{Cc}"); // R2
  private static final long HUNDRED = 10_000; // 100 percent, in hundredths

  private PixCharge() {}

  /**
   * The fields {@link #buildImmediate} takes, all text. Use an empty Optional for a field left out.
   *
   * @param receiver the Pix key that receives (R4)
   * @param amount the amount in reais, such as {@code 37.00} (R5)
   * @param payerTaxId the CPF or CNPJ of the payer, masked or not (R6). Comes with {@code
   *     payerName}.
   * @param payerName the name of the payer, up to 200 characters (R7)
   * @param expiration the time to live in seconds (R8). Without it, one day.
   * @param message the text shown to the payer, up to 140 characters (R9)
   */
  public record ImmediateChargeInput(
      @Nullable String receiver,
      @Nullable String amount,
      Optional<String> payerTaxId,
      Optional<String> payerName,
      Optional<String> expiration,
      Optional<String> message) {}

  /**
   * The fields {@link #buildDue} takes, all text. Use an empty Optional for a field left out.
   *
   * @param receiver the Pix key that receives (R4)
   * @param amount the amount in reais, such as {@code 123.45} (R5)
   * @param dueDate the due date, {@code YYYY-MM-DD} (R10)
   * @param payerTaxId the CPF or CNPJ of the payer, masked or not (R6)
   * @param payerName the name of the payer, up to 200 characters (R7)
   * @param validityDays for how many days after the due date it can be paid (R11). Without it, 30.
   * @param fineType {@code 1} fixed amount, {@code 2} percent (R12)
   * @param fineValue the fine, with {@code fineType} (R12)
   * @param interestType {@code 1} to {@code 8}: amount or percent, per day, month or year, in
   *     calendar or business days (R13)
   * @param interestValue the interest, with {@code interestType} (R13)
   * @param rebateType {@code 1} fixed amount, {@code 2} percent (R14)
   * @param rebateValue the rebate, with {@code rebateType} (R14)
   * @param discountType {@code 1} and {@code 2} until {@code discountDate}; {@code 3} to {@code 6}
   *     for each day of early payment (R15)
   * @param discountValue the discount, with {@code discountType} (R15)
   * @param discountDate the last day of a discount of type {@code 1} or {@code 2}
   * @param message the text shown to the payer, up to 140 characters (R9)
   */
  public record DueChargeInput(
      @Nullable String receiver,
      @Nullable String amount,
      @Nullable String dueDate,
      @Nullable String payerTaxId,
      @Nullable String payerName,
      Optional<String> validityDays,
      Optional<String> fineType,
      Optional<String> fineValue,
      Optional<String> interestType,
      Optional<String> interestValue,
      Optional<String> rebateType,
      Optional<String> rebateValue,
      Optional<String> discountType,
      Optional<String> discountValue,
      Optional<String> discountDate,
      Optional<String> message) {}

  /** Options for {@link #getLastPaymentDate}. An absent UF means national holidays only. */
  public static final class GetLastPaymentDateOptions {
    private final Optional<String> uf;

    private GetLastPaymentDateOptions(Optional<String> uf) {
      this.uf = uf;
    }

    /** A builder with every option at its default. */
    public static Builder builder() {
      return new Builder();
    }

    /** Builds a {@link GetLastPaymentDateOptions}. */
    public static final class Builder {
      private Optional<String> uf = Optional.empty();

      private Builder() {}

      /** The UF whose holidays count too, for example {@code SP}. */
      public Builder uf(@Nullable String value) {
        this.uf = Optional.ofNullable(value);
        return this;
      }

      /** Builds the options. */
      public GetLastPaymentDateOptions build() {
        return new GetLastPaymentDateOptions(uf);
      }
    }
  }

  /**
   * A type and a value: a fine, an interest, a rebate or a discount, in hundredths for the value.
   */
  private record Pair(String type, long value) {}

  /**
   * Whether the value can be the txid of a charge: 26 to 35 letters and digits (R1). Never throws
   * because of the value.
   */
  public static boolean isValidTxid(@Nullable String value) {
    return Normalise.bounded(value).filter(txid -> TXID.matcher(txid).matches()).isPresent();
  }

  /**
   * Builds the JSON body of an immediate charge, for {@code PUT /cob/{txid}} or {@code POST /cob}
   * of the Pix API (R3). It sends nothing. Throws {@link BrasilInterfaceException} ({@code
   * INVALID_ARGUMENT}) for the first field that is wrong, or for a null record.
   */
  public static String buildImmediate(@Nullable ImmediateChargeInput fields) {
    String fn = "pixCharge.buildImmediate";
    if (fields == null) {
      throw BrasilInterfaceException.badArgument(
          fn, "fields", "pixCharge.R3", fn + ": fields must be an object");
    }
    Reader read = new Reader(fn);
    String receiver = read.receiver(fields.receiver());
    long amount = read.amount(fields.amount());
    String payer = read.optionalPayer(fields.payerTaxId(), fields.payerName());
    long seconds = read.whole("expiration", "pixCharge.R8", SECONDS, fields.expiration(), 86_400);
    if (seconds < 1 || seconds > MAX_SECONDS) {
      throw read.bad("expiration", "pixCharge.R8");
    }
    String head = "{\"calendario\":{\"expiracao\":" + seconds + "}" + payer;
    return head
        + ",\"valor\":{\"original\":"
        + money(amount)
        + "}"
        + read.end(receiver, fields.message());
  }

  /**
   * Builds the JSON body of a charge with a due date, for {@code PUT /cobv/{txid}} of the Pix API
   * (R3). It sends nothing and has no clock: the PSP refuses a due date in the past. The errors are
   * those of {@link #buildImmediate}.
   */
  public static String buildDue(@Nullable DueChargeInput fields) {
    String fn = "pixCharge.buildDue";
    if (fields == null) {
      throw BrasilInterfaceException.badArgument(
          fn, "fields", "pixCharge.R3", fn + ": fields must be an object");
    }
    Reader read = new Reader(fn);
    final String receiver = read.receiver(fields.receiver());
    long amount = read.amount(fields.amount());
    String dueDate = read.required("dueDate", fields.dueDate());
    OptionalLong parsed = IsoDate.parseDay(dueDate);
    if (parsed.isEmpty()) {
      throw read.bad("dueDate", "pixCharge.R10");
    }
    long due = parsed.getAsLong();
    final String payer =
        read.payer(
            read.document(read.required("payerTaxId", fields.payerTaxId())),
            read.required("payerName", fields.payerName()));
    final long days = read.whole("validityDays", "pixCharge.R11", DAYS, fields.validityDays(), 30);
    final Pair fine =
        read.pair("fine", "pixCharge.R12", "12", fields.fineType(), fields.fineValue());
    final Pair interest =
        read.pair(
            "interest", "pixCharge.R13", "12345678", fields.interestType(), fields.interestValue());
    Pair rebate =
        read.pair("rebate", "pixCharge.R14", "12", fields.rebateType(), fields.rebateValue());
    if (rebate != null && rebate.value() >= ("1".equals(rebate.type()) ? amount : HUNDRED)) {
      throw read.bad("rebateValue", "pixCharge.R14");
    }
    Pair discount =
        read.pair(
            "discount", "pixCharge.R15", "123456", fields.discountType(), fields.discountValue());
    if (discount != null
        && discount.value() >= ("134".contains(discount.type()) ? amount : HUNDRED)) {
      throw read.bad("discountValue", "pixCharge.R15");
    }
    @Nullable String until = fields.discountDate().orElse(null);
    OptionalLong last = IsoDate.parseDay(until);
    boolean fixed = discount != null && "12".contains(discount.type());
    if (fixed ? last.isEmpty() || last.getAsLong() > due : until != null) {
      throw read.bad("discountDate", "pixCharge.R15");
    }
    String values =
        "\"original\":"
            + money(amount)
            + part("multa", fine)
            + part("juros", interest)
            + part("abatimento", rebate)
            + desconto(discount, until);
    String head =
        "{\"calendario\":{\"dataDeVencimento\":\""
            + dueDate
            + "\",\"validadeAposVencimento\":"
            + days
            + "}"
            + payer;
    return head + ",\"valor\":{" + values + "}" + read.end(receiver, fields.message());
  }

  /**
   * The last day a charge with a due date can be paid (R16). A due date that is not a business day
   * moves to the next one, {@code validityDays} calendar days are counted from it, and the last day
   * moves the same way. {@code closedDays} lists the holidays of the payer's city, which the
   * library does not know. Pass an empty list for none. The list is not changed.
   *
   * <p>Throws {@link BrasilInterfaceException}: {@code INVALID_INPUT} for a bad due date, {@code
   * INVALID_ARGUMENT} for bad {@code validityDays}, {@code closedDays} or options, {@code
   * UNSUPPORTED} for a UF whose holidays are on hold, {@code OUT_OF_RANGE} past 9999-12-31.
   */
  public static String getLastPaymentDate(
      @Nullable String dueDate, long validityDays, @Nullable List<String> closedDays) {
    return getLastPaymentDate(dueDate, validityDays, closedDays, null);
  }

  /** As {@link #getLastPaymentDate(String, long, List)}, with the options given. */
  public static String getLastPaymentDate(
      @Nullable String dueDate,
      long validityDays,
      @Nullable List<String> closedDays,
      @Nullable GetLastPaymentDateOptions options) {
    String fn = "pixCharge.getLastPaymentDate";
    Optional<String> uf = options == null ? Optional.empty() : options.uf;
    BusinessDays calendar = new BusinessDays(Holidays.rowsFor(fn, uf, "pixCharge.R17"));
    if (validityDays < 0) {
      throw BrasilInterfaceException.badArgument(
          fn, "validityDays", "pixCharge.R18", fn + ": validityDays must be 0 or more");
    }
    Set<Long> closed = closedDayNumbers(fn, closedDays);
    OptionalLong parsed = IsoDate.parseDay(dueDate);
    if (parsed.isEmpty()) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, fn, "pixCharge.R18", fn + ": the due date is not a real day");
    }
    long start = open(calendar, closed, parsed.getAsLong());
    // The sum is refused before it is made, so it cannot overflow (R19).
    long last =
        validityDays > IsoDate.LAST - start
            ? IsoDate.LAST + 1
            : open(calendar, closed, start + validityDays);
    if (!IsoDate.inRange(last)) {
      throw new BrasilInterfaceException(
          ErrorKind.OUT_OF_RANGE, fn, "pixCharge.R19", fn + ": the last day is after 9999-12-31");
    }
    return IsoDate.isoDate(last);
  }

  /**
   * The first day from {@code day} that is a business day and not closed. It stops past 9999-12-31.
   */
  private static long open(BusinessDays calendar, Set<Long> closed, long day) {
    long next = day;
    while (IsoDate.inRange(next) && (!calendar.isBusiness(next) || closed.contains(next))) {
      next++;
    }
    return next;
  }

  /** The closed days as day numbers (R17). The list is only read. */
  private static Set<Long> closedDayNumbers(String fn, @Nullable List<String> closedDays) {
    if (closedDays == null) {
      throw BrasilInterfaceException.badArgument(
          fn, "closedDays", "pixCharge.R17", fn + ": closedDays must be a list of dates");
    }
    Set<Long> closed = new HashSet<>();
    for (String day : closedDays) {
      OptionalLong parsed = IsoDate.parseDay(day);
      if (parsed.isEmpty()) {
        throw BrasilInterfaceException.badArgument(
            fn, "closedDays", "pixCharge.R17", fn + ": closedDays must be a list of dates");
      }
      closed.add(parsed.getAsLong());
    }
    return closed;
  }

  /**
   * Text as a JSON string. The fields have no control character, so only two characters need a
   * backslash (R3).
   */
  private static String quote(String text) {
    return "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"") + "\"";
  }

  /** Hundredths as a JSON string with two places, such as {@code "37.00"}. */
  private static String money(long cents) {
    return "\"" + String.format(Locale.ROOT, "%d.%02d", cents / 100, cents % 100) + "\"";
  }

  /** The {@code multa}, {@code juros} or {@code abatimento} object, or empty when there is none. */
  private static String part(String name, @Nullable Pair pair) {
    if (pair == null) {
      return "";
    }
    return ",\""
        + name
        + "\":{\"modalidade\":"
        + pair.type()
        + ",\"valorPerc\":"
        + money(pair.value())
        + "}";
  }

  /** The {@code desconto} object of the discount, or empty when there is none. */
  private static String desconto(@Nullable Pair discount, @Nullable String until) {
    if (discount == null) {
      return "";
    }
    String value = "\"valorPerc\":" + money(discount.value());
    boolean fixed = "12".contains(discount.type());
    String how =
        fixed ? "\"descontoDataFixa\":[{\"data\":\"" + until + "\"," + value + "}]" : value;
    return ",\"desconto\":{\"modalidade\":" + discount.type() + "," + how + "}";
  }

  /**
   * The checks of one charge, in the order of its fields. Each one throws at the first wrong field.
   */
  private static final class Reader {
    private final String fn;

    Reader(String fn) {
      this.fn = fn;
    }

    BrasilInterfaceException bad(String field, String rule) {
      return BrasilInterfaceException.badArgument(fn, field, rule, fn + ": bad " + field);
    }

    /** A required text field. Null is refused (R3). */
    String required(String field, @Nullable String value) {
      if (value == null) {
        throw bad(field, "pixCharge.R3");
      }
      return value;
    }

    /** The Pix key that receives, quoted and without the spaces at its ends (R4). */
    String receiver(@Nullable String value) {
      String key = required("receiver", value);
      if (!PixKey.isValid(key)) {
        throw bad("receiver", "pixCharge.R4");
      }
      return quote(Normalise.trim(key));
    }

    /** The amount, above zero in hundredths (R5). */
    long amount(@Nullable String value) {
      return positive("amount", "pixCharge.R5", required("amount", value));
    }

    /** An amount above zero, in hundredths (R5). */
    long positive(String field, String rule, String value) {
      if (!MONEY.matcher(value).matches()) {
        throw bad(field, rule);
      }
      long cents = new BigDecimal(value).movePointRight(2).longValueExact();
      if (cents == 0) {
        throw bad(field, rule);
      }
      return cents;
    }

    /** A whole number of seconds or days, or {@code standard} when left out. */
    long whole(String field, String rule, Pattern shape, Optional<String> value, long standard) {
      if (value.isEmpty()) {
        return standard;
      }
      if (!shape.matcher(value.get()).matches()) {
        throw bad(field, rule);
      }
      return Long.parseLong(value.get());
    }

    /** The {@code devedor} object of an immediate charge, or empty when it has no payer (R7). */
    String optionalPayer(Optional<String> taxId, Optional<String> name) {
      @Nullable String document = taxId.isPresent() ? document(taxId.get()) : null;
      if (document == null && name.isEmpty()) {
        return "";
      }
      if (document == null || name.isEmpty()) {
        throw bad("payerName", "pixCharge.R7");
      }
      return payer(document, name.get());
    }

    /** The {@code cpf} or {@code cnpj} member of the payer, without the mask (R6). */
    String document(String id) {
      if (Cpf.isValid(id)) {
        return "\"cpf\":\"" + Cpf.parse(id) + "\"";
      }
      if (Cnpj.isValid(id)) {
        return "\"cnpj\":\"" + Cnpj.parse(id) + "\"";
      }
      throw bad("payerTaxId", "pixCharge.R6");
    }

    /** The {@code devedor} object, with a leading comma. */
    String payer(String document, String name) {
      return ",\"devedor\":{"
          + document
          + ",\"nome\":"
          + text("payerName", "pixCharge.R7", 200, name)
          + "}";
    }

    /** A text field of 1 to {@code max} code points, quoted. A control character breaks R2. */
    String text(String field, String rule, int max, String value) {
      int length = value.codePointCount(0, value.length());
      if (length < 1 || length > max) {
        throw bad(field, rule);
      }
      if (CONTROL.matcher(value).find()) {
        throw bad(field, "pixCharge.R2");
      }
      return quote(value);
    }

    /**
     * The type and the value of a fine, interest, rebate or discount, or null when both are left
     * out.
     */
    @Nullable Pair pair(
        String name, String rule, String types, Optional<String> type, Optional<String> value) {
      if (type.isPresent() && (type.get().length() != 1 || !types.contains(type.get()))) {
        throw bad(name + "Type", rule);
      }
      if (type.isEmpty() && value.isEmpty()) {
        return null;
      }
      if (type.isEmpty() || value.isEmpty()) {
        throw bad(name + "Value", rule);
      }
      return new Pair(type.get(), positive(name + "Value", rule, value.get()));
    }

    /**
     * The closing fields, {@code chave} and {@code solicitacaoPagador}, and the end of the object
     * (R9).
     */
    String end(String receiver, Optional<String> message) {
      String note = "";
      if (message.isPresent()) {
        note = ",\"solicitacaoPagador\":" + text("message", "pixCharge.R9", 140, message.get());
      }
      return ",\"chave\":" + receiver + note + "}";
    }
  }
}
