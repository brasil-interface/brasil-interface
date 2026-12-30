package br.com.brasilinterface;

import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import org.jspecify.annotations.Nullable;

/** Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to R4, DEC-451). */
public final class NfeCheck {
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
  public static List<String> check(
      @Nullable String accessKey,
      @Nullable String issuerCnpj,
      @Nullable String recipientDocument,
      long productsTotalCents,
      long discountCents,
      long icmsDesonCents,
      long additionsCents,
      long invoiceTotalCents) {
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
   * Checks NCM, CFOP, CST/CSOSN, and item total ({@code quantity * unitPriceCents ==
   * itemTotalCents}) of one NF-e item, returning issue codes in fixed order (nfeCheck.R4).
   */
  public static List<String> checkItem(
      @Nullable String ncmCode,
      @Nullable String cfopCode,
      @Nullable String taxSituation,
      long quantity,
      long unitPriceCents,
      long itemTotalCents) {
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
    if (quantity < 0 || unitPriceCents < 0 || itemTotalCents < 0) {
      issues.add("negative_amount");
    } else if (!BigInteger.valueOf(quantity)
        .multiply(BigInteger.valueOf(unitPriceCents))
        .equals(BigInteger.valueOf(itemTotalCents))) {
      issues.add("item_total_mismatch");
    }
    return List.copyOf(issues);
  }
}
