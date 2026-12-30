package br.com.brasilinterface;

import java.math.BigInteger;
import org.jspecify.annotations.Nullable;

/**
 * Regular-regime CBS and IBS calculation per LC 214/2025 with HALF_EVEN rounding (ibsCbs.R1-R3).
 */
public final class IbsCbs {
  private static final BigInteger SCALE = BigInteger.valueOf(1_000_000L);
  private static final BigInteger TWO = BigInteger.valueOf(2L);
  private static final long MAX_RATE = 1_000_000L;

  private IbsCbs() {}

  /**
   * Input fields for {@link #calculate}: base amount in cents and rates in 1/10000 of a percent
   * (R1).
   */
  public record IbsCbsInput(
      long baseCents, long cbsRate, long ibsUfRate, long ibsMunRate, long reductionRate) {}

  /** Result of {@link #calculate}: CBS, state IBS, municipal IBS, and totals in cents (R3). */
  public record IbsCbsResult(
      long cbsCents, long ibsUfCents, long ibsMunCents, long ibsTotalCents, long totalCents) {}

  /**
   * Computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding
   * (ibsCbs.R1, R2).
   */
  public static long effectiveRate(long nominalRate, long reductionRate) {
    if (!isValidRate(nominalRate) || !isValidRate(reductionRate)) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT,
          "ibsCbs.effectiveRate",
          "ibsCbs.R1",
          "ibsCbs.effectiveRate: rates must be integers between 0 and 1000000");
    }
    return mulDivHalfEven(
        BigInteger.valueOf(nominalRate), BigInteger.valueOf(MAX_RATE - reductionRate));
  }

  /**
   * Computes regular-regime CBS and IBS (UF + municipal) amounts in cents with HALF_EVEN rounding
   * (ibsCbs.R1-R3).
   */
  public static IbsCbsResult calculate(@Nullable IbsCbsInput fields) {
    if (fields == null) {
      throw BrasilInterfaceException.badArgument(
          "ibsCbs.calculate", "fields", "ibsCbs.R1", "ibsCbs.calculate: fields is required");
    }
    long baseCents = fields.baseCents();
    long cbsRate = fields.cbsRate();
    long ibsUfRate = fields.ibsUfRate();
    long ibsMunRate = fields.ibsMunRate();
    long reductionRate = fields.reductionRate();
    if (baseCents < 0
        || !isValidRate(cbsRate)
        || !isValidRate(ibsUfRate)
        || !isValidRate(ibsMunRate)
        || !isValidRate(reductionRate)) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT,
          "ibsCbs.calculate",
          "ibsCbs.R1",
          "ibsCbs.calculate: baseCents must be >= 0 and rates must be integers between 0 and"
              + " 1000000");
    }
    BigInteger base = BigInteger.valueOf(baseCents);
    long cbsCents = mulDivHalfEven(base, BigInteger.valueOf(effectiveRate(cbsRate, reductionRate)));
    long ibsUfCents =
        mulDivHalfEven(base, BigInteger.valueOf(effectiveRate(ibsUfRate, reductionRate)));
    long ibsMunCents =
        mulDivHalfEven(base, BigInteger.valueOf(effectiveRate(ibsMunRate, reductionRate)));
    long ibsTotalCents = ibsUfCents + ibsMunCents;
    long totalCents = cbsCents + ibsTotalCents;
    return new IbsCbsResult(cbsCents, ibsUfCents, ibsMunCents, ibsTotalCents, totalCents);
  }

  private static boolean isValidRate(long value) {
    return value >= 0 && value <= MAX_RATE;
  }

  private static long mulDivHalfEven(BigInteger a, BigInteger b) {
    BigInteger[] qr = a.multiply(b).divideAndRemainder(SCALE);
    BigInteger q = qr[0];
    BigInteger twice = qr[1].multiply(TWO);
    int cmp = twice.compareTo(SCALE);
    if (cmp > 0 || (cmp == 0 && q.testBit(0))) {
      q = q.add(BigInteger.ONE);
    }
    return q.longValueExact();
  }
}
