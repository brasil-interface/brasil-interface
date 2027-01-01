package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Optional;
import java.util.function.Function;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;

class PayrollTest {
  @Test
  void calculateInssMatchesSpecCasesAndBrackets() {
    Payroll.InssResult zero = Payroll.calculateInss(new Payroll.InssInput("0.00", "2026-06"));
    assertEquals("0.00", zero.contribution());
    assertEquals("0.00", zero.contributionBase());
    assertEquals("8475.55", zero.ceiling());
    assertEquals("0.00", zero.effectiveRate());
    assertEquals("Portaria Interministerial MPS/MF nº 13/2026", zero.act());

    Payroll.InssResult b1 = Payroll.calculateInss(new Payroll.InssInput("1621.00", "2026-01"));
    assertEquals("121.57", b1.contribution());
    assertEquals("7.50", b1.effectiveRate());

    Payroll.InssResult b2 = Payroll.calculateInss(new Payroll.InssInput("2000", "2026-03"));
    assertEquals("155.68", b2.contribution());
    assertEquals("2000.00", b2.contributionBase());

    Payroll.InssResult b3 = Payroll.calculateInss(new Payroll.InssInput("3000.5", "2026-05"));
    assertEquals("248.64", b3.contribution());
    assertEquals("3000.50", b3.contributionBase());

    Payroll.InssResult mid = Payroll.calculateInss(new Payroll.InssInput("6000.00", "2026-06"));
    assertEquals("641.50", mid.contribution());
    assertEquals("6000.00", mid.contributionBase());
    assertEquals("10.69", mid.effectiveRate());

    Payroll.InssResult cap = Payroll.calculateInss(new Payroll.InssInput("10000.00", "2026-12"));
    assertEquals("988.07", cap.contribution());
    assertEquals("8475.55", cap.contributionBase());
    assertEquals("9.88", cap.effectiveRate());
  }

  @Test
  void calculateInssRejectsBadInputsAndOutOfRangeMonths() throws ReflectiveOperationException {
    Function<Payroll.InssInput, Payroll.InssResult> fn = Payroll::calculateInss;
    BrasilInterfaceException nullIn =
        assertThrows(BrasilInterfaceException.class, () -> fn.apply(null));
    assertEquals(ErrorKind.INVALID_ARGUMENT, nullIn.getKind());
    assertEquals(Optional.of("fields"), nullIn.getField());

    BrasilInterfaceException nullGross =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateInss(inssInput(null, "2026-06")));
    assertEquals(ErrorKind.INVALID_ARGUMENT, nullGross.getKind());
    assertEquals("payroll.R1", nullGross.getRule());
    assertEquals(Optional.of("grossSalary"), nullGross.getField());

    BrasilInterfaceException badGross =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateInss(new Payroll.InssInput("-1.00", "2026-06")));
    assertEquals(ErrorKind.INVALID_ARGUMENT, badGross.getKind());
    assertEquals("payroll.R1", badGross.getRule());

    BrasilInterfaceException nullMonth =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateInss(inssInput("5000.00", null)));
    assertEquals(ErrorKind.INVALID_ARGUMENT, nullMonth.getKind());
    assertEquals("payroll.R2", nullMonth.getRule());
    assertEquals(Optional.of("month"), nullMonth.getField());

    BrasilInterfaceException badMonth =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateInss(new Payroll.InssInput("5000.00", "2026-13")));
    assertEquals(ErrorKind.INVALID_ARGUMENT, badMonth.getKind());
    assertEquals("payroll.R2", badMonth.getRule());
    assertEquals(Optional.of("month"), badMonth.getField());

    BrasilInterfaceException after =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateInss(new Payroll.InssInput("5000.00", "2027-01")));
    assertEquals(ErrorKind.OUT_OF_RANGE, after.getKind());
    assertEquals("payroll.R3", after.getRule());

    BrasilInterfaceException before =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateInss(new Payroll.InssInput("5000.00", "2025-12")));
    assertEquals(ErrorKind.OUT_OF_RANGE, before.getKind());
    assertEquals("payroll.R3", before.getRule());
  }

  @Test
  void calculateIrpfMatchesSpecCasesAndDeductions() {
    Payroll.IrpfResult r5k =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "5000.00",
                "2026-06",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals("0.00", r5k.tax());
    assertEquals("312.89", r5k.taxBeforeReduction());
    assertEquals("312.89", r5k.reduction());
    assertEquals("4392.80", r5k.taxableBase());
    assertEquals("607.20", r5k.deductionUsed());
    assertTrue(r5k.usedSimplified());
    assertEquals("Lei nº 15.191/2025; Lei nº 15.270/2025", r5k.act());

    Payroll.IrpfResult r6k =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "6000.00",
                "2026-06",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals("385.11", r6k.tax());
    assertEquals("564.86", r6k.taxBeforeReduction());
    assertEquals("179.75", r6k.reduction());
    assertEquals("5358.50", r6k.taxableBase());
    assertEquals("641.50", r6k.deductionUsed());
    assertFalse(r6k.usedSimplified());

    Payroll.IrpfResult r10k =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "10000.00",
                "2026-06",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals("1569.55", r10k.tax());
    assertEquals("1569.55", r10k.taxBeforeReduction());
    assertEquals("0.00", r10k.reduction());
    assertEquals("9011.93", r10k.taxableBase());
    assertEquals("988.07", r10k.deductionUsed());
    assertFalse(r10k.usedSimplified());

    // Explicit INSS, dependents, alimony and other deductions.
    Payroll.IrpfResult withDeductions =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "6000.00",
                "2026-06",
                Optional.of("500.00"),
                Optional.of(2L),
                Optional.of("100.00"),
                Optional.of("50.00")));
    assertEquals("1029.18", withDeductions.deductionUsed());
    assertEquals("4970.82", withDeductions.taxableBase());
    assertFalse(withDeductions.usedSimplified());

    // Exempt gross (taxable base = 0).
    Payroll.IrpfResult exempt =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "500.00",
                "2026-06",
                Optional.of("0.00"),
                Optional.of(0L),
                Optional.empty(),
                Optional.empty()));
    assertEquals("0.00", exempt.taxableBase());
    assertEquals("0.00", exempt.tax());

    // Fade band upper boundary (7350.00) yields 0.00 reduction.
    Payroll.IrpfResult fadeEnd =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "7350.00",
                "2026-06",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals("0.00", fadeEnd.reduction());

    // Lei 15.270/2025: 0.133145 * 7000.00 = 932.015 rounds to 932.02 before the subtraction.
    Payroll.IrpfResult r7k =
        Payroll.calculateIrpf(
            new Payroll.IrpfInput(
                "7000.00",
                "2026-06",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals("46.60", r7k.reduction());
    assertEquals("801.36", r7k.taxBeforeReduction());
    assertEquals("754.76", r7k.tax());
  }

  @Test
  void calculateIrpfRejectsInvalidArgumentsAndOutOfRangeMonths()
      throws ReflectiveOperationException {
    BrasilInterfaceException badDep =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    new Payroll.IrpfInput(
                        "5000.00",
                        "2026-06",
                        Optional.of("500.00"),
                        Optional.of(-1L),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.INVALID_ARGUMENT, badDep.getKind());
    assertEquals("payroll.R5", badDep.getRule());
    assertEquals(Optional.of("dependents"), badDep.getField());

    BrasilInterfaceException nullOpt =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    irpfInput(
                        "5000.00",
                        "2026-06",
                        null,
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.INVALID_ARGUMENT, nullOpt.getKind());
    assertEquals(Optional.of("inss"), nullOpt.getField());
    assertEquals("payroll.R1", nullOpt.getRule());

    BrasilInterfaceException nullDep =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    irpfInput(
                        "5000.00",
                        "2026-06",
                        Optional.empty(),
                        null,
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.INVALID_ARGUMENT, nullDep.getKind());
    assertEquals(Optional.of("dependents"), nullDep.getField());
    assertEquals("payroll.R5", nullDep.getRule());

    BrasilInterfaceException after =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    new Payroll.IrpfInput(
                        "5000.00",
                        "2027-01",
                        Optional.of("500.00"),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.OUT_OF_RANGE, after.getKind());
    assertEquals("payroll.R3", after.getRule());

    BrasilInterfaceException before =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    new Payroll.IrpfInput(
                        "5000.00",
                        "2025-12",
                        Optional.of("500.00"),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.OUT_OF_RANGE, before.getKind());
    assertEquals("payroll.R3", before.getRule());

    // Arguments are validated before INSS/IRPF table lookup even when inss is absent.
    BrasilInterfaceException depBeforeTable =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    new Payroll.IrpfInput(
                        "5000.00",
                        "2027-01",
                        Optional.empty(),
                        Optional.of(-1L),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.INVALID_ARGUMENT, depBeforeTable.getKind());
    assertEquals("payroll.calculateIrpf", depBeforeTable.getFunction());
    assertEquals(Optional.of("dependents"), depBeforeTable.getField());

    BrasilInterfaceException alimonyBeforeTable =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    new Payroll.IrpfInput(
                        "5000.00",
                        "2027-01",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.of("bad"),
                        Optional.empty())));
    assertEquals(ErrorKind.INVALID_ARGUMENT, alimonyBeforeTable.getKind());
    assertEquals("payroll.calculateIrpf", alimonyBeforeTable.getFunction());
    assertEquals(Optional.of("alimony"), alimonyBeforeTable.getField());

    BrasilInterfaceException otherBeforeTable =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateIrpf(
                    new Payroll.IrpfInput(
                        "5000.00",
                        "2027-01",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.of("bad"))));
    assertEquals(ErrorKind.INVALID_ARGUMENT, otherBeforeTable.getKind());
    assertEquals("payroll.calculateIrpf", otherBeforeTable.getFunction());
    assertEquals(Optional.of("otherDeductions"), otherBeforeTable.getField());
  }

  @Test
  void calculateFgtsMatchesSpecCasesAndValidatesCategory() {
    Payroll.FgtsResult def =
        Payroll.calculateFgts(new Payroll.FgtsInput("6000.00", Optional.empty()));
    assertEquals("480.00", def.deposit());
    assertEquals("8.00", def.rate());
    assertEquals("Lei nº 8.036/1990, art. 15", def.act());

    Payroll.FgtsResult std =
        Payroll.calculateFgts(new Payroll.FgtsInput("6000.00", Optional.of("standard")));
    assertEquals("480.00", std.deposit());
    assertEquals("8.00", std.rate());

    Payroll.FgtsResult app =
        Payroll.calculateFgts(new Payroll.FgtsInput("1621.00", Optional.of("apprentice")));
    assertEquals("32.42", app.deposit());
    assertEquals("2.00", app.rate());

    Payroll.FgtsResult smallCents =
        Payroll.calculateFgts(new Payroll.FgtsInput("1.00", Optional.empty()));
    assertEquals("0.08", smallCents.deposit());

    BrasilInterfaceException badCat =
        assertThrows(
            BrasilInterfaceException.class,
            () -> Payroll.calculateFgts(new Payroll.FgtsInput("1621.00", Optional.of("unknown"))));
    assertEquals(ErrorKind.INVALID_ARGUMENT, badCat.getKind());
    assertEquals("payroll.R6", badCat.getRule());
    assertEquals(Optional.of("category"), badCat.getField());
  }

  @Test
  void calculateSalaryMatchesSpecCase() {
    Payroll.SalaryResult res =
        Payroll.calculateSalary(
            new Payroll.SalaryInput(
                "6000.00",
                "2026-06",
                Optional.empty(),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()));
    assertEquals("6000.00", res.grossSalary());
    assertEquals("641.50", res.inss());
    assertEquals("385.11", res.irpf());
    assertEquals("4973.39", res.netSalary());
    assertEquals("480.00", res.fgts());

    BrasilInterfaceException badCat =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateSalary(
                    new Payroll.SalaryInput(
                        "6000.00",
                        "2027-01",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.of("unknown"))));
    assertEquals(ErrorKind.INVALID_ARGUMENT, badCat.getKind());
    assertEquals("payroll.calculateSalary", badCat.getFunction());
    assertEquals(Optional.of("fgtsCategory"), badCat.getField());
    assertEquals("payroll.R6", badCat.getRule());

    BrasilInterfaceException badDep =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateSalary(
                    new Payroll.SalaryInput(
                        "6000.00",
                        "2027-01",
                        Optional.of(-1L),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.INVALID_ARGUMENT, badDep.getKind());
    assertEquals("payroll.calculateSalary", badDep.getFunction());
    assertEquals(Optional.of("dependents"), badDep.getField());
    assertEquals("payroll.R5", badDep.getRule());

    BrasilInterfaceException outOfRange =
        assertThrows(
            BrasilInterfaceException.class,
            () ->
                Payroll.calculateSalary(
                    new Payroll.SalaryInput(
                        "6000.00",
                        "2027-01",
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty(),
                        Optional.empty())));
    assertEquals(ErrorKind.OUT_OF_RANGE, outOfRange.getKind());
    assertEquals("payroll.calculateSalary", outOfRange.getFunction());
    assertEquals("payroll.R3", outOfRange.getRule());
  }

  private static Payroll.InssInput inssInput(@Nullable Object... parts)
      throws ReflectiveOperationException {
    return (Payroll.InssInput)
        Payroll.InssInput.class.getDeclaredConstructors()[0].newInstance(parts);
  }

  private static Payroll.IrpfInput irpfInput(@Nullable Object... parts)
      throws ReflectiveOperationException {
    return (Payroll.IrpfInput)
        Payroll.IrpfInput.class.getDeclaredConstructors()[0].newInstance(parts);
  }
}
