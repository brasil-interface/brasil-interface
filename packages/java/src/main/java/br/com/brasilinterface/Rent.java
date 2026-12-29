package br.com.brasilinterface;

import java.math.BigDecimal;
import java.math.BigInteger;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** The rent adjusted by the accumulated change of a price index (rent.R1 to R8). */
public final class Rent {
  private static final String FN = "rent.adjust";
  private static final Pattern AMOUNT =
      Pattern.compile("(?<whole>[0-9]+)(?:\\.(?<cents>[0-9]{1,2}))?");
  private static final Pattern RATE =
      Pattern.compile("(?<sign>-?)(?<whole>[0-9]{1,3})(?:\\.(?<places>[0-9]{1,10}))?");

  /** 100%, in the unit of {@link #rateOf}. */
  private static final BigInteger ONE = BigInteger.TEN.pow(12);

  private static final int FACTOR_PLACES = 8;
  private static final BigInteger LIMIT = BigInteger.TEN.pow(14); // R8, in centavos

  private Rent() {}

  /** What {@link #adjust} returns: {@code "1093.00"} and {@code "1.09299949"}. */
  public record RentAdjustment(String amount, String factor) {}

  /**
   * The rent adjusted by the accumulated change of a price index, by the method of the Banco
   * Central (rent.R4). {@code amount} is the rent of today, like {@code "1500.00"}. {@code
   * monthlyRates} lists the change of each month in percent, like {@code "0.52"}, from 12 to 600
   * months; {@code bcbSgs.ipca} gives them for the IPCA. A fall of the index lowers the rent
   * (rent.R7). Throws {@link BrasilInterfaceException}: {@code invalid_argument} for bad {@code
   * monthlyRates}, {@code invalid_input} for a bad amount, {@code out_of_range} for a rent of one
   * trillion or more.
   */
  public static RentAdjustment adjust(
      @Nullable String amount, @Nullable List<String> monthlyRates) {
    BigInteger factor = factorOf(monthlyRates);
    Matcher m = AMOUNT.matcher(Normalise.bounded(amount).orElse(""));
    if (!m.matches()) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT, FN, "rent.R1", FN + ": amount is not like 1234.5");
    }
    String cents = Optional.ofNullable(m.group("cents")).orElse("");
    BigInteger today = new BigInteger(m.group("whole") + (cents + "00").substring(0, 2));
    BigInteger adjusted = rounded(today.multiply(factor), BigInteger.TEN.pow(FACTOR_PLACES));
    if (today.compareTo(LIMIT) >= 0 || adjusted.compareTo(LIMIT) >= 0) {
      throw new BrasilInterfaceException(
          ErrorKind.OUT_OF_RANGE, FN, "rent.R8", FN + ": the rent is one trillion or more");
    }
    return new RentAdjustment(
        new BigDecimal(adjusted).movePointLeft(2).toPlainString(),
        new BigDecimal(factor).movePointLeft(FACTOR_PLACES).toPlainString());
  }

  /** The exact product of the monthly changes (R2 to R4), rounded to eight places (R5). */
  private static BigInteger factorOf(@Nullable List<String> monthlyRates) {
    if (monthlyRates == null) {
      throw badRate();
    }
    List<BigInteger> rates = new ArrayList<>();
    for (String text : monthlyRates) {
      BigInteger rate = rateOf(text);
      if (rate == null) {
        throw badRate();
      }
      rates.add(rate);
    }
    if (rates.size() < 12 || rates.size() > 600) {
      throw BrasilInterfaceException.badArgument(
          FN, "monthlyRates", "rent.R3", FN + ": monthlyRates must have 12 to 600 months");
    }
    BigInteger product = rates.stream().map(ONE::add).reduce(BigInteger.ONE, BigInteger::multiply);
    return rounded(product.multiply(BigInteger.TEN.pow(FACTOR_PLACES)), ONE.pow(rates.size()));
  }

  /** A monthly change of R2 in units of 0.0000000001%, or null when it is not one. */
  private static @Nullable BigInteger rateOf(@Nullable String text) {
    if (text == null) {
      return null;
    }
    Matcher m = RATE.matcher(text);
    if (!m.matches()) {
      return null;
    }
    String places = Optional.ofNullable(m.group("places")).orElse("");
    BigInteger rate =
        new BigInteger(
            m.group("sign") + m.group("whole") + (places + "0000000000").substring(0, 10));
    return rate.compareTo(ONE.negate()) > 0 ? rate : null;
  }

  private static BrasilInterfaceException badRate() {
    return BrasilInterfaceException.badArgument(
        FN, "monthlyRates", "rent.R2", FN + ": monthlyRates must be a list like 0.52");
  }

  /** {@code n / d}, rounded half up. */
  private static BigInteger rounded(BigInteger n, BigInteger d) {
    return n.multiply(BigInteger.TWO).add(d).divide(d.multiply(BigInteger.TWO));
  }
}
