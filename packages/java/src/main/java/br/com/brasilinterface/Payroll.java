package br.com.brasilinterface;

import java.math.BigInteger;
import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Monthly payroll calculations: INSS, IRRF, FGTS and combined net salary (payroll.R1 to R7). */
public final class Payroll {
  private static final BigInteger TWO = BigInteger.valueOf(2);
  private static final BigInteger EIGHT = BigInteger.valueOf(8);
  private static final BigInteger TEN = BigInteger.TEN;
  private static final BigInteger HUNDRED = BigInteger.valueOf(100);
  private static final BigInteger TEN_THOUSAND = BigInteger.valueOf(10_000);

  private static final String FGTS_ACT = "Lei nº 8.036/1990, art. 15";
  private static final Pattern DECIMAL_PATTERN =
      Pattern.compile("(?:0|[1-9][0-9]{0,14})(?:\\.[0-9]{1,2})?");
  private static final Pattern MONTH_PATTERN = Pattern.compile("[0-9]{4}-(0[1-9]|1[0-2])");

  private static final List<InssTable> INSS_TABLES =
      List.of(
          new InssTable(
              "2026-01",
              "2026-12",
              "Portaria Interministerial MPS/MF nº 13/2026",
              BigInteger.valueOf(847_555),
              List.of(
                  new InssBracket(0, 162_100, 750),
                  new InssBracket(162_100, 290_284, 900),
                  new InssBracket(290_284, 435_427, 1_200),
                  new InssBracket(435_427, 847_555, 1_400))));

  private static final List<IrpfTable> IRPF_TABLES =
      List.of(
          new IrpfTable(
              "2026-01",
              "2026-12",
              "Lei nº 15.191/2025; Lei nº 15.270/2025",
              BigInteger.valueOf(18_959),
              BigInteger.valueOf(60_720),
              List.of(
                  new IrpfBracket(242_880, 0, 0),
                  new IrpfBracket(282_665, 750, 18_216),
                  new IrpfBracket(375_105, 1_500, 39_416),
                  new IrpfBracket(466_468, 2_250, 67_549),
                  new IrpfBracket(null, 2_750, 90_873)),
              BigInteger.valueOf(500_000),
              BigInteger.valueOf(31_289),
              BigInteger.valueOf(735_000),
              BigInteger.valueOf(97_862),
              BigInteger.valueOf(133_145),
              BigInteger.valueOf(1_000_000)));

  private Payroll() {}

  /** Input for {@link #calculateInss(InssInput)}. */
  public record InssInput(String grossSalary, String month) {}

  /** Result of {@link #calculateInss(InssInput)}. */
  public record InssResult(
      String contribution,
      String contributionBase,
      String ceiling,
      String effectiveRate,
      String act) {}

  /** Input for {@link #calculateIrpf(IrpfInput)}. */
  public record IrpfInput(
      String grossSalary,
      String month,
      Optional<String> inss,
      Optional<Long> dependents,
      Optional<String> alimony,
      Optional<String> otherDeductions) {}

  /** Result of {@link #calculateIrpf(IrpfInput)}. */
  public record IrpfResult(
      String tax,
      String taxBeforeReduction,
      String reduction,
      String taxableBase,
      String deductionUsed,
      boolean usedSimplified,
      String act) {}

  /** Input for {@link #calculateFgts(FgtsInput)}. */
  public record FgtsInput(String grossSalary, Optional<String> category) {}

  /** Result of {@link #calculateFgts(FgtsInput)}. */
  public record FgtsResult(String deposit, String rate, String act) {}

  /** Input for {@link #calculateSalary(SalaryInput)}. */
  public record SalaryInput(
      String grossSalary,
      String month,
      Optional<Long> dependents,
      Optional<String> alimony,
      Optional<String> otherDeductions,
      Optional<String> fgtsCategory) {}

  /** Result of {@link #calculateSalary(SalaryInput)}. */
  public record SalaryResult(
      String grossSalary, String inss, String irpf, String netSalary, String fgts) {}

  private record InssBracket(BigInteger lo, BigInteger hi, BigInteger rateBps) {
    InssBracket(long lo, long hi, long rateBps) {
      this(BigInteger.valueOf(lo), BigInteger.valueOf(hi), BigInteger.valueOf(rateBps));
    }
  }

  private record InssTable(
      String validFrom,
      String validUntil,
      String act,
      BigInteger ceiling,
      List<InssBracket> brackets) {}

  private record IrpfBracket(@Nullable BigInteger upTo, BigInteger rateBps, BigInteger parcel) {
    IrpfBracket(@Nullable Integer upTo, long rateBps, long parcel) {
      this(
          upTo == null ? null : BigInteger.valueOf(upTo),
          BigInteger.valueOf(rateBps),
          BigInteger.valueOf(parcel));
    }
  }

  private record IrpfTable(
      String validFrom,
      String validUntil,
      String act,
      BigInteger dependentDeduction,
      BigInteger simplifiedDiscount,
      List<IrpfBracket> brackets,
      BigInteger reductionZeroUpTo,
      BigInteger reductionMax,
      BigInteger reductionFadeUpTo,
      BigInteger reductionIntercept,
      BigInteger reductionSlopeNum,
      BigInteger reductionSlopeDen) {}

  private record InssComputation(BigInteger contribution, BigInteger base) {}

  private record IrpfComputation(
      BigInteger tax,
      BigInteger taxBeforeReduction,
      BigInteger reduction,
      BigInteger taxableBase,
      BigInteger deductionUsed,
      boolean usedSimplified,
      String act) {}

  /**
   * Computes the progressive employee INSS contribution for a reference month (payroll.R1 to R4).
   */
  public static InssResult calculateInss(InssInput input) {
    String fn = "payroll.calculateInss";
    requireInput(fn, input);
    BigInteger gross = parseCents(fn, "grossSalary", input.grossSalary());
    String month = parseMonth(fn, input.month());
    InssTable table = findInssTable(fn, month);
    InssComputation comp = computeInssCents(gross, table);
    BigInteger effectiveRate =
        gross.signum() == 0
            ? BigInteger.ZERO
            : divHalfUp(comp.contribution().multiply(TEN_THOUSAND), gross);
    return new InssResult(
        formatCents(comp.contribution()),
        formatCents(comp.base()),
        formatCents(table.ceiling()),
        formatCents(effectiveRate),
        table.act());
  }

  /**
   * Computes monthly withheld IRRF income tax, including automatic simplified discount selection
   * and the Lei nº 15.270/2025 reduction (payroll.R1 to R5).
   */
  public static IrpfResult calculateIrpf(IrpfInput input) {
    String fn = "payroll.calculateIrpf";
    requireInput(fn, input);
    BigInteger gross = parseCents(fn, "grossSalary", input.grossSalary());
    String month = parseMonth(fn, input.month());
    Optional<String> inssOpt = requireOptional(fn, "inss", input.inss());
    @Nullable BigInteger explicitInss =
        inssOpt.isPresent() ? parseCents(fn, "inss", inssOpt.get()) : null;
    BigInteger dependents =
        parseDependents(fn, requireOptional(fn, "dependents", input.dependents()));
    BigInteger alimony = parseOptionalCents(fn, "alimony", input.alimony());
    BigInteger otherDeductions = parseOptionalCents(fn, "otherDeductions", input.otherDeductions());
    BigInteger inssCents =
        explicitInss != null
            ? explicitInss
            : computeInssCents(gross, findInssTable(fn, month)).contribution();
    IrpfTable table = findIrpfTable(fn, month);
    IrpfComputation comp =
        computeIrpf(gross, inssCents, dependents, alimony, otherDeductions, table);
    return new IrpfResult(
        formatCents(comp.tax()),
        formatCents(comp.taxBeforeReduction()),
        formatCents(comp.reduction()),
        formatCents(comp.taxableBase()),
        formatCents(comp.deductionUsed()),
        comp.usedSimplified(),
        comp.act());
  }

  /** Computes the monthly employer FGTS deposit: 8% standard or 2% apprentice (payroll.R1, R6). */
  public static FgtsResult calculateFgts(FgtsInput input) {
    String fn = "payroll.calculateFgts";
    requireInput(fn, input);
    BigInteger gross = parseCents(fn, "grossSalary", input.grossSalary());
    BigInteger ratePct = parseFgtsRatePct(fn, "category", input.category());
    BigInteger deposit = gross.multiply(ratePct).divide(HUNDRED);
    return new FgtsResult(formatCents(deposit), formatCents(ratePct.multiply(HUNDRED)), FGTS_ACT);
  }

  /**
   * Computes INSS, IRRF, net salary and employer FGTS deposit for a monthly salary (payroll.R1 to
   * R7).
   */
  public static SalaryResult calculateSalary(SalaryInput input) {
    String fn = "payroll.calculateSalary";
    requireInput(fn, input);
    BigInteger gross = parseCents(fn, "grossSalary", input.grossSalary());
    String month = parseMonth(fn, input.month());
    BigInteger dependents =
        parseDependents(fn, requireOptional(fn, "dependents", input.dependents()));
    BigInteger alimony = parseOptionalCents(fn, "alimony", input.alimony());
    BigInteger otherDeductions = parseOptionalCents(fn, "otherDeductions", input.otherDeductions());
    BigInteger fgtsRatePct = parseFgtsRatePct(fn, "fgtsCategory", input.fgtsCategory());
    InssTable inssTable = findInssTable(fn, month);
    InssComputation inssComp = computeInssCents(gross, inssTable);
    IrpfTable irpfTable = findIrpfTable(fn, month);
    BigInteger taxCents =
        computeIrpf(gross, inssComp.contribution(), dependents, alimony, otherDeductions, irpfTable)
            .tax();
    BigInteger fgtsCents = gross.multiply(fgtsRatePct).divide(HUNDRED);
    BigInteger netCents = gross.subtract(inssComp.contribution()).subtract(taxCents);
    return new SalaryResult(
        formatCents(gross),
        formatCents(inssComp.contribution()),
        formatCents(taxCents),
        formatCents(netCents),
        formatCents(fgtsCents));
  }

  private static IrpfComputation computeIrpf(
      BigInteger gross,
      BigInteger inssCents,
      BigInteger dependents,
      BigInteger alimony,
      BigInteger otherDeductions,
      IrpfTable table) {
    BigInteger legalDeductions =
        inssCents
            .add(dependents.multiply(table.dependentDeduction()))
            .add(alimony)
            .add(otherDeductions);
    boolean usedSimplified = table.simplifiedDiscount().compareTo(legalDeductions) > 0;
    BigInteger deductionUsed = usedSimplified ? table.simplifiedDiscount() : legalDeductions;
    BigInteger taxableBase = gross.subtract(deductionUsed).max(BigInteger.ZERO);

    List<IrpfBracket> brackets = table.brackets();
    int idx = 0;
    while (brackets.get(idx).upTo() != null
        && taxableBase.compareTo(brackets.get(idx).upTo()) > 0) {
      idx++;
    }
    IrpfBracket bracket = brackets.get(idx);
    BigInteger taxBeforeReduction =
        divHalfUp(taxableBase.multiply(bracket.rateBps()), TEN_THOUSAND)
            .subtract(bracket.parcel())
            .max(BigInteger.ZERO);

    BigInteger reduction = BigInteger.ZERO;
    if (gross.compareTo(table.reductionZeroUpTo()) <= 0) {
      reduction = taxBeforeReduction.min(table.reductionMax());
    } else if (gross.compareTo(table.reductionFadeUpTo()) <= 0) {
      BigInteger num =
          table
              .reductionIntercept()
              .multiply(table.reductionSlopeDen())
              .subtract(gross.multiply(table.reductionSlopeNum()))
              .max(BigInteger.ZERO);
      BigInteger rawReduction = divHalfUp(num, table.reductionSlopeDen());
      reduction = taxBeforeReduction.min(rawReduction);
    }

    BigInteger tax = taxBeforeReduction.subtract(reduction);
    return new IrpfComputation(
        tax,
        taxBeforeReduction,
        reduction,
        taxableBase,
        deductionUsed,
        usedSimplified,
        table.act());
  }

  private static void requireInput(String fn, @Nullable Object input) {
    if (input == null) {
      throw BrasilInterfaceException.badArgument(
          fn, "fields", "payroll.R1", fn + ": fields must not be null");
    }
  }

  private static <T> Optional<T> requireOptional(String fn, String field, Optional<T> value) {
    if (value == null) {
      throw BrasilInterfaceException.badArgument(
          fn,
          field,
          "dependents".equals(field) ? "payroll.R5" : "payroll.R1",
          fn + ": " + field + " must not be null");
    }
    return value;
  }

  private static BigInteger parseCents(String fn, String field, @Nullable String value) {
    if (value == null || !DECIMAL_PATTERN.matcher(value).matches()) {
      throw BrasilInterfaceException.badArgument(
          fn,
          field,
          "payroll.R1",
          fn + ": " + field + " must be a non-negative decimal with at most 2 decimal places");
    }
    int dot = value.indexOf('.');
    String intPart = dot < 0 ? value : value.substring(0, dot);
    String fracPart = dot < 0 ? "" : value.substring(dot + 1);
    if (fracPart.isEmpty()) {
      fracPart = "00";
    } else if (fracPart.length() == 1) {
      fracPart += "0";
    }
    return new BigInteger(intPart).multiply(HUNDRED).add(new BigInteger(fracPart));
  }

  private static BigInteger parseOptionalCents(String fn, String field, Optional<String> value) {
    Optional<String> opt = requireOptional(fn, field, value);
    return opt.isPresent() ? parseCents(fn, field, opt.get()) : BigInteger.ZERO;
  }

  private static BigInteger parseFgtsRatePct(
      String fn, String field, Optional<String> categoryOpt) {
    String category = requireOptional(fn, field, categoryOpt).orElse("standard");
    if (!"standard".equals(category) && !"apprentice".equals(category)) {
      throw BrasilInterfaceException.badArgument(
          fn, field, "payroll.R6", fn + ": " + field + " must be 'standard' or 'apprentice'");
    }
    return "apprentice".equals(category) ? TWO : EIGHT;
  }

  private static BigInteger parseDependents(String fn, Optional<Long> raw) {
    if (raw.isEmpty()) {
      return BigInteger.ZERO;
    }
    long value = raw.get();
    if (value < 0) {
      throw BrasilInterfaceException.badArgument(
          fn, "dependents", "payroll.R5", fn + ": dependents must be a non-negative integer");
    }
    return BigInteger.valueOf(value);
  }

  private static String parseMonth(String fn, @Nullable String value) {
    if (value == null || !MONTH_PATTERN.matcher(value).matches()) {
      throw BrasilInterfaceException.badArgument(
          fn, "month", "payroll.R2", fn + ": month must be in YYYY-MM format");
    }
    return value;
  }

  private static String formatCents(BigInteger cents) {
    BigInteger[] qr = cents.divideAndRemainder(HUNDRED);
    String frac = qr[1].compareTo(TEN) < 0 ? "0" + qr[1] : qr[1].toString();
    return qr[0] + "." + frac;
  }

  private static BigInteger divHalfUp(BigInteger num, BigInteger den) {
    return num.add(den.divide(TWO)).divide(den);
  }

  private static boolean inRange(String month, String from, String until) {
    return month.compareTo(from) >= 0 && month.compareTo(until) <= 0;
  }

  private static InssTable findInssTable(String fn, String month) {
    for (InssTable table : INSS_TABLES) {
      if (inRange(month, table.validFrom(), table.validUntil())) {
        return table;
      }
    }
    throw new BrasilInterfaceException(
        ErrorKind.OUT_OF_RANGE,
        fn,
        "payroll.R3",
        fn + ": no official INSS table for month " + month);
  }

  private static IrpfTable findIrpfTable(String fn, String month) {
    for (IrpfTable table : IRPF_TABLES) {
      if (inRange(month, table.validFrom(), table.validUntil())) {
        return table;
      }
    }
    throw new BrasilInterfaceException(
        ErrorKind.OUT_OF_RANGE,
        fn,
        "payroll.R3",
        fn + ": no official IRPF table for month " + month);
  }

  private static InssComputation computeInssCents(BigInteger grossCents, InssTable table) {
    BigInteger base = grossCents.min(table.ceiling());
    BigInteger total = BigInteger.ZERO;
    for (InssBracket b : table.brackets()) {
      if (base.compareTo(b.lo()) > 0) {
        BigInteger slice = base.min(b.hi()).subtract(b.lo());
        total = total.add(slice.multiply(b.rateBps()).divide(TEN_THOUSAND));
      }
    }
    return new InssComputation(total, base);
  }
}
