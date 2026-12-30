package br.com.brasilinterface;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to R4, DEC-451). */
public final class NfeCheck {
  private static final BigInteger ITEM_SCALE = BigInteger.valueOf(1_000_000_000_000L);
  private static final BigInteger TWO = BigInteger.valueOf(2);
  private static final Pattern DECIMAL_FORM = Pattern.compile("\\A([0-9]+)(?:\\.([0-9]+))?\\z");

  /** Input fields for {@link #check(NfeCheckInput)} (nfeCheck.R1 to nfeCheck.R3). */
  public record NfeCheckInput(
      @Nullable String accessKey,
      @Nullable String issuerCnpj,
      @Nullable String recipientDocument,
      long productsTotalCents,
      long discountCents,
      long icmsDesonCents,
      long additionsCents,
      long invoiceTotalCents) {}

  /** Input fields for {@link #checkItem(NfeCheckItemInput)} (nfeCheck.R4). */
  public record NfeCheckItemInput(
      @Nullable String ncmCode,
      @Nullable String cfopCode,
      @Nullable String taxSituation,
      @Nullable String quantity,
      @Nullable String unitPrice,
      long itemTotalCents) {}

  private NfeCheck() {}

  /**
   * Computes the expected NF-e total ({@code vNF}, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1,
   * nfeCheck.R2). Throws {@code invalid_input} if any amount is negative.
   */
  public static long expectedTotal(
      long productsTotalCents, long discountCents, long icmsDesonCents, long additionsCents) {
    if (productsTotalCents < 0 || discountCents < 0 || icmsDesonCents < 0 || additionsCents < 0) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT,
          "nfeCheck.expectedTotal",
          "nfeCheck.R1",
          "nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents");
    }
    return productsTotalCents - discountCents - icmsDesonCents + additionsCents;
  }

  /**
   * Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e
   * fields, returning issue codes in fixed order (nfeCheck.R3).
   */
  public static List<String> check(NfeCheckInput fields) {
    String accessKey = fields.accessKey();
    String issuerCnpj = fields.issuerCnpj();
    String recipientDocument = fields.recipientDocument();
    long productsTotalCents = fields.productsTotalCents();
    long discountCents = fields.discountCents();
    long icmsDesonCents = fields.icmsDesonCents();
    long additionsCents = fields.additionsCents();
    long invoiceTotalCents = fields.invoiceTotalCents();
    List<String> issues = new ArrayList<>();
    boolean keyValid = NfeKey.isValid(accessKey);
    if (!keyValid) {
      issues.add("invalid_access_key");
    }
    boolean issuerValid = Cnpj.isValid(issuerCnpj);
    if (!issuerValid) {
      issues.add("invalid_issuer_cnpj");
    }
    if (keyValid && issuerValid) {
      String keyIssuer = NfeKey.getInfo(accessKey).issuer();
      String canonicalIssuer = Cnpj.parse(issuerCnpj);
      if (!keyIssuer.equals(canonicalIssuer)) {
        issues.add("issuer_key_mismatch");
      }
    }
    if (recipientDocument != null
        && !Normalise.trim(recipientDocument).isEmpty()
        && !Cpf.isValid(recipientDocument)
        && !Cnpj.isValid(recipientDocument)) {
      issues.add("invalid_recipient_document");
    }
    boolean amountsOk =
        productsTotalCents >= 0
            && discountCents >= 0
            && icmsDesonCents >= 0
            && additionsCents >= 0
            && invoiceTotalCents >= 0;
    if (!amountsOk) {
      issues.add("negative_amount");
    } else {
      long expected = productsTotalCents - discountCents - icmsDesonCents + additionsCents;
      if (invoiceTotalCents != expected) {
        issues.add("total_mismatch");
      }
    }
    return List.copyOf(issues);
  }

  /**
   * Checks NCM, CFOP, CST/CSOSN, and item total ({@code qCom * vUnCom} vs {@code vProd} with R$
   * 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item, returning issue codes in fixed order
   * (nfeCheck.R4).
   */
  public static List<String> checkItem(NfeCheckItemInput fields) {
    String ncmCode = fields.ncmCode();
    String cfopCode = fields.cfopCode();
    String taxSituation = fields.taxSituation();
    String quantity = fields.quantity();
    String unitPrice = fields.unitPrice();
    long itemTotalCents = fields.itemTotalCents();
    List<String> issues = new ArrayList<>();
    if (!Ncm.isValid(ncmCode)) {
      issues.add("invalid_ncm");
    }
    if (!Cfop.isValid(cfopCode)) {
      issues.add("invalid_cfop");
    }
    if (!Cst.isValid(taxSituation) && !Csosn.isValid(taxSituation)) {
      issues.add("invalid_tax_situation");
    }
    BigInteger qScaled = parseDecimalScaled(quantity, 11, 4);
    BigInteger uScaled = parseDecimalScaled(unitPrice, 11, 10);
    if (qScaled == null || uScaled == null || itemTotalCents < 0) {
      issues.add("negative_amount");
    } else {
      BigInteger expectedCents = roundHalfEvenDiv(qScaled.multiply(uScaled), ITEM_SCALE);
      BigInteger diff = expectedCents.subtract(BigInteger.valueOf(itemTotalCents)).abs();
      if (diff.compareTo(BigInteger.ONE) > 0) {
        issues.add("item_total_mismatch");
      }
    }
    return List.copyOf(issues);
  }

  private static @Nullable BigInteger parseDecimalScaled(
      @Nullable String value, int maxInt, int maxFrac) {
    if (value == null) {
      return null;
    }
    String s = Normalise.trim(value);
    Matcher match = DECIMAL_FORM.matcher(s);
    if (!match.matches()) {
      return null;
    }
    String intPart = match.group(1);
    String fracPart = match.group(2) == null ? "" : match.group(2);
    if (intPart.length() > maxInt || fracPart.length() > maxFrac) {
      return null;
    }
    return new BigInteger(intPart + fracPart + "0".repeat(maxFrac - fracPart.length()));
  }

  private static BigInteger roundHalfEvenDiv(BigInteger numerator, BigInteger denom) {
    BigInteger[] qr = numerator.divideAndRemainder(denom);
    BigInteger q = qr[0];
    BigInteger twice = qr[1].multiply(TWO);
    int cmp = twice.compareTo(denom);
    if (cmp > 0 || (cmp == 0 && q.testBit(0))) {
      return q.add(BigInteger.ONE);
    }
    return q;
  }
}
