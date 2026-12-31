using Xunit;

namespace BrasilInterface.Tests;

/// <summary>payroll: INSS, IRRF, FGTS, and net salary calculations and validation rules.</summary>
public class PayrollTests
{
    [Theory]
    [InlineData("0.00", "2026-06", "0.00", "0.00", "8475.55", "0.00")]
    [InlineData("1621.00", "2026-01", "121.57", "1621.00", "8475.55", "7.50")]
    [InlineData("6000.00", "2026-06", "641.50", "6000.00", "8475.55", "10.69")]
    [InlineData("10000.00", "2026-12", "988.07", "8475.55", "8475.55", "9.88")]
    public void CalculatesProgressiveInss(
        string grossSalary,
        string month,
        string contribution,
        string contributionBase,
        string ceiling,
        string effectiveRate)
    {
        InssResult result = Payroll.CalculateInss(new InssInput { GrossSalary = grossSalary, Month = month });
        Assert.Equal(contribution, result.Contribution);
        Assert.Equal(contributionBase, result.ContributionBase);
        Assert.Equal(ceiling, result.Ceiling);
        Assert.Equal(effectiveRate, result.EffectiveRate);
        Assert.Equal("Portaria Interministerial MPS/MF nº 13/2026", result.Act);
    }

    [Fact]
    public void RejectsInssInvalidInputsAndUnknownMonth()
    {
        BrasilInterfaceException outOfRange = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateInss(new InssInput { GrossSalary = "5000.00", Month = "2027-01" }));
        Assert.Equal(ErrorKind.OutOfRange, outOfRange.Kind);
        Assert.Equal("payroll.R3", outOfRange.Rule);

        BrasilInterfaceException badMonth = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateInss(new InssInput { GrossSalary = "5000.00", Month = "2026-13" }));
        Assert.Equal(ErrorKind.InvalidArgument, badMonth.Kind);
        Assert.Equal("payroll.R2", badMonth.Rule);
        Assert.Equal("month", badMonth.Field);

        BrasilInterfaceException badGross = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateInss(new InssInput { GrossSalary = "-1.00", Month = "2026-06" }));
        Assert.Equal(ErrorKind.InvalidArgument, badGross.Kind);
        Assert.Equal("payroll.R1", badGross.Rule);
        Assert.Equal("grossSalary", badGross.Field);

        BrasilInterfaceException nullInput = Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateInss(null));
        Assert.Equal(ErrorKind.InvalidArgument, nullInput.Kind);
        Assert.Equal("payroll.R1", nullInput.Rule);
        Assert.Equal("fields", nullInput.Field);

        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateInss(new InssInput { GrossSalary = null!, Month = "2026-06" }));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateInss(new InssInput { GrossSalary = "5000.00", Month = null! }));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateInss(new InssInput { GrossSalary = "5000.00", Month = "2025-12" }));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateIrpf(null));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateFgts(null));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateSalary(null));
        Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2027-01", Inss = "500.00" }));
        Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2025-12", Inss = "500.00" }));

        IrpfResult zeroGross = Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "0.00", Month = "2026-06" });
        Assert.Equal("0.00", zeroGross.Tax);

        IrpfResult fadeCapped = Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "6000.00", Month = "2026-06", Alimony = "3000.00" });
        Assert.Equal("0.00", fadeCapped.Tax);

        SalaryResult withDeductions = Payroll.CalculateSalary(new SalaryInput
        {
            GrossSalary = "6000.00",
            Month = "2026-06",
            Alimony = "500.00",
            OtherDeductions = "100.00",
        });
        Assert.Equal("6000.00", withDeductions.GrossSalary);
    }

    [Fact]
    public void CalculatesIrpfAcrossReductionBands()
    {
        IrpfResult zero = Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2026-06" });
        Assert.Equal("0.00", zero.Tax);
        Assert.Equal("312.89", zero.TaxBeforeReduction);
        Assert.Equal("312.89", zero.Reduction);
        Assert.Equal("4392.80", zero.TaxableBase);
        Assert.Equal("607.20", zero.DeductionUsed);
        Assert.True(zero.UsedSimplified);
        Assert.Equal("Lei nº 15.191/2025; Lei nº 15.270/2025", zero.Act);

        IrpfResult fade = Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "6000.00", Month = "2026-06" });
        Assert.Equal("385.11", fade.Tax);
        Assert.Equal("564.86", fade.TaxBeforeReduction);
        Assert.Equal("179.75", fade.Reduction);
        Assert.Equal("5358.50", fade.TaxableBase);
        Assert.Equal("641.50", fade.DeductionUsed);
        Assert.False(fade.UsedSimplified);

        IrpfResult fadeRounding = Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "7000.00", Month = "2026-06" });
        Assert.Equal("46.61", fadeRounding.Reduction);

        IrpfResult full = Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "10000.00", Month = "2026-06" });
        Assert.Equal("1569.55", full.Tax);
        Assert.Equal("1569.55", full.TaxBeforeReduction);
        Assert.Equal("0.00", full.Reduction);
        Assert.Equal("9011.93", full.TaxableBase);
        Assert.Equal("988.07", full.DeductionUsed);
        Assert.False(full.UsedSimplified);
    }

    [Fact]
    public void CalculatesIrpfWithDependentsAlimonyOtherDeductionsAndInssOverride()
    {
        IrpfResult result = Payroll.CalculateIrpf(new IrpfInput
        {
            GrossSalary = "5000",
            Month = "2026-06",
            Inss = "500.5",
            Dependents = 2,
            Alimony = "100.00",
            OtherDeductions = "50.00",
        });
        // Legal deductions: 500.50 + 2 * 189.59 + 100.00 + 50.00 = 1029.68 (> 607.20 simplified)
        Assert.False(result.UsedSimplified);
        Assert.Equal("1029.68", result.DeductionUsed);
        Assert.Equal("3970.32", result.TaxableBase);
        Assert.Equal("0.00", result.Tax);

        BrasilInterfaceException badDependents = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2026-06", Dependents = -1 }));
        Assert.Equal(ErrorKind.InvalidArgument, badDependents.Kind);
        Assert.Equal("payroll.R5", badDependents.Rule);
        Assert.Equal("dependents", badDependents.Field);
        Assert.Equal("payroll.calculateIrpf", badDependents.Function);
    }

    [Fact]
    public void ValidatesIrpfDeductionsBeforeTableLookup()
    {
        BrasilInterfaceException badDependents = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2027-01", Dependents = -1 }));
        Assert.Equal(ErrorKind.InvalidArgument, badDependents.Kind);
        Assert.Equal("payroll.calculateIrpf", badDependents.Function);
        Assert.Equal("dependents", badDependents.Field);
        Assert.Equal("payroll.R5", badDependents.Rule);

        BrasilInterfaceException badAlimony = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2027-01", Alimony = "bad" }));
        Assert.Equal(ErrorKind.InvalidArgument, badAlimony.Kind);
        Assert.Equal("payroll.calculateIrpf", badAlimony.Function);
        Assert.Equal("alimony", badAlimony.Field);
        Assert.Equal("payroll.R1", badAlimony.Rule);

        BrasilInterfaceException badOther = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new IrpfInput { GrossSalary = "5000.00", Month = "2027-01", OtherDeductions = "-5.00" }));
        Assert.Equal(ErrorKind.InvalidArgument, badOther.Kind);
        Assert.Equal("payroll.calculateIrpf", badOther.Function);
        Assert.Equal("otherDeductions", badOther.Field);
        Assert.Equal("payroll.R1", badOther.Rule);
    }

    [Fact]
    public void CalculatesFgtsAndRejectsUnknownCategory()
    {
        FgtsResult standard = Payroll.CalculateFgts(new FgtsInput { GrossSalary = "6000.00" });
        Assert.Equal("480.00", standard.Deposit);
        Assert.Equal("8.00", standard.Rate);
        Assert.Equal("Lei nº 8.036/1990, art. 15", standard.Act);

        FgtsResult apprentice = Payroll.CalculateFgts(new FgtsInput { GrossSalary = "1621.00", Category = "apprentice" });
        Assert.Equal("32.42", apprentice.Deposit);
        Assert.Equal("2.00", apprentice.Rate);

        BrasilInterfaceException badCategory = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateFgts(new FgtsInput { GrossSalary = "1621.00", Category = "unknown" }));
        Assert.Equal(ErrorKind.InvalidArgument, badCategory.Kind);
        Assert.Equal("payroll.R6", badCategory.Rule);
        Assert.Equal("category", badCategory.Field);
    }

    [Fact]
    public void CalculatesCombinedSalary()
    {
        SalaryResult result = Payroll.CalculateSalary(new SalaryInput { GrossSalary = "6000.00", Month = "2026-06" });
        Assert.Equal("6000.00", result.GrossSalary);
        Assert.Equal("641.50", result.Inss);
        Assert.Equal("385.11", result.Irpf);
        Assert.Equal("4973.39", result.NetSalary);
        Assert.Equal("480.00", result.Fgts);

        SalaryResult apprentice = Payroll.CalculateSalary(new SalaryInput
        {
            GrossSalary = "1621.00",
            Month = "2026-06",
            FgtsCategory = "apprentice",
        });
        Assert.Equal("32.42", apprentice.Fgts);
    }

    [Fact]
    public void ReportsCalculateSalaryFunctionAndFieldOnErrors()
    {
        BrasilInterfaceException outOfRange = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateSalary(new SalaryInput { GrossSalary = "6000.00", Month = "2027-01" }));
        Assert.Equal(ErrorKind.OutOfRange, outOfRange.Kind);
        Assert.Equal("payroll.calculateSalary", outOfRange.Function);
        Assert.Equal("payroll.R3", outOfRange.Rule);

        BrasilInterfaceException badFgts = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateSalary(new SalaryInput { GrossSalary = "6000.00", Month = "2026-06", FgtsCategory = "unknown" }));
        Assert.Equal(ErrorKind.InvalidArgument, badFgts.Kind);
        Assert.Equal("payroll.calculateSalary", badFgts.Function);
        Assert.Equal("fgtsCategory", badFgts.Field);
        Assert.Equal("payroll.R6", badFgts.Rule);

        BrasilInterfaceException badDependents = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateSalary(new SalaryInput { GrossSalary = "6000.00", Month = "2027-01", Dependents = -1 }));
        Assert.Equal(ErrorKind.InvalidArgument, badDependents.Kind);
        Assert.Equal("payroll.calculateSalary", badDependents.Function);
        Assert.Equal("dependents", badDependents.Field);
        Assert.Equal("payroll.R5", badDependents.Rule);
    }
}
