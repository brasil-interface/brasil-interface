using System.Globalization;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>Input for <see cref="Payroll.CalculateInss(InssInput?)"/>.</summary>
public sealed record InssInput
{
    /// <summary>Gross monthly salary as a non-negative decimal string with up to 2 decimal places.</summary>
    public required string GrossSalary { get; init; }

    /// <summary>Reference month in <c>YYYY-MM</c> format.</summary>
    public required string Month { get; init; }
}

/// <summary>Result of <see cref="Payroll.CalculateInss(InssInput?)"/>.</summary>
public sealed record InssResult(
    string Contribution,
    string ContributionBase,
    string Ceiling,
    string EffectiveRate,
    string Act);

/// <summary>Input for <see cref="Payroll.CalculateIrpf(IrpfInput?)"/>.</summary>
public sealed record IrpfInput
{
    /// <summary>Gross monthly salary as a non-negative decimal string with up to 2 decimal places.</summary>
    public required string GrossSalary { get; init; }

    /// <summary>Reference month in <c>YYYY-MM</c> format.</summary>
    public required string Month { get; init; }

    /// <summary>Employee INSS contribution override; when null it is computed automatically.</summary>
    public string? Inss { get; init; }

    /// <summary>Number of legal dependents; defaults to 0 when null.</summary>
    public long? Dependents { get; init; }

    /// <summary>Court-ordered alimony deduction; defaults to 0.00 when null.</summary>
    public string? Alimony { get; init; }

    /// <summary>Other legal deductions; defaults to 0.00 when null.</summary>
    public string? OtherDeductions { get; init; }
}

/// <summary>Result of <see cref="Payroll.CalculateIrpf(IrpfInput?)"/>.</summary>
public sealed record IrpfResult(
    string Tax,
    string TaxBeforeReduction,
    string Reduction,
    string TaxableBase,
    string DeductionUsed,
    bool UsedSimplified,
    string Act);

/// <summary>Input for <see cref="Payroll.CalculateFgts(FgtsInput?)"/>.</summary>
public sealed record FgtsInput
{
    /// <summary>Gross monthly salary as a non-negative decimal string with up to 2 decimal places.</summary>
    public required string GrossSalary { get; init; }

    /// <summary>Employment category: <c>standard</c> (default) or <c>apprentice</c>.</summary>
    public string? Category { get; init; }
}

/// <summary>Result of <see cref="Payroll.CalculateFgts(FgtsInput?)"/>.</summary>
public sealed record FgtsResult(
    string Deposit,
    string Rate,
    string Act);

/// <summary>Input for <see cref="Payroll.CalculateSalary(SalaryInput?)"/>.</summary>
public sealed record SalaryInput
{
    /// <summary>Gross monthly salary as a non-negative decimal string with up to 2 decimal places.</summary>
    public required string GrossSalary { get; init; }

    /// <summary>Reference month in <c>YYYY-MM</c> format.</summary>
    public required string Month { get; init; }

    /// <summary>Number of legal dependents; defaults to 0 when null.</summary>
    public long? Dependents { get; init; }

    /// <summary>Court-ordered alimony deduction; defaults to 0.00 when null.</summary>
    public string? Alimony { get; init; }

    /// <summary>Other legal deductions; defaults to 0.00 when null.</summary>
    public string? OtherDeductions { get; init; }

    /// <summary>FGTS employment category: <c>standard</c> (default) or <c>apprentice</c>.</summary>
    public string? FgtsCategory { get; init; }
}

/// <summary>Result of <see cref="Payroll.CalculateSalary(SalaryInput?)"/>.</summary>
public sealed record SalaryResult(
    string GrossSalary,
    string Inss,
    string Irpf,
    string NetSalary,
    string Fgts);

/// <summary>Monthly employee INSS, withheld IRRF, and employer FGTS calculations (payroll.R1 to R7).</summary>
public static class Payroll
{
    private const string FgtsAct = "Lei nº 8.036/1990, art. 15";

    private static readonly Regex DecimalPattern = new(@"\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z", RegexOptions.CultureInvariant);
    private static readonly Regex MonthPattern = new(@"\A[0-9]{4}-(0[1-9]|1[0-2])\z", RegexOptions.CultureInvariant);

    private static readonly InssTable[] InssTables =
    [
        new(
            "2026-01",
            "2026-12",
            "Portaria Interministerial MPS/MF nº 13/2026",
            847555,
            [
                new(0, 162100, 750),
                new(162100, 290284, 900),
                new(290284, 435427, 1200),
                new(435427, 847555, 1400),
            ]),
    ];

    private static readonly IrpfTable[] IrpfTables =
    [
        new(
            "2026-01",
            "2026-12",
            "Lei nº 15.191/2025; Lei nº 15.270/2025",
            18959,
            60720,
            [
                new(242880, 0, 0),
                new(282665, 750, 18216),
                new(375105, 1500, 39416),
                new(466468, 2250, 67549),
                new(null, 2750, 90873),
            ],
            500000,
            31289,
            735000,
            97862,
            133145,
            1000000),
    ];

    private sealed record InssBracket(Int128 Lo, Int128 Hi, Int128 RateBps);

    private sealed record InssTable(
        string ValidFrom,
        string ValidUntil,
        string Act,
        Int128 Ceiling,
        InssBracket[] Brackets);

    private sealed record IrpfBracket(Int128? UpTo, Int128 RateBps, Int128 Parcel);

    private sealed record IrpfTable(
        string ValidFrom,
        string ValidUntil,
        string Act,
        Int128 DependentDeduction,
        Int128 SimplifiedDiscount,
        IrpfBracket[] Brackets,
        Int128 ReductionZeroUpTo,
        Int128 ReductionMax,
        Int128 ReductionFadeUpTo,
        Int128 ReductionIntercept,
        Int128 ReductionSlopeNum,
        Int128 ReductionSlopeDen);

    /// <summary>Computes the progressive employee INSS contribution for a reference month.</summary>
    public static InssResult CalculateInss(InssInput? input)
    {
        const string fn = "payroll.calculateInss";
        if (input is null)
        {
            throw BrasilInterfaceException.BadArgument(fn, "fields", "payroll.R1", "fields must be a record");
        }

        Int128 gross = ParseCents(fn, "grossSalary", input.GrossSalary);
        string month = ParseMonth(fn, input.Month);
        InssTable table = FindInssTable(fn, month);
        (Int128 contribution, Int128 contributionBase) = ComputeInssCents(gross, table);
        Int128 effectiveRate = gross == 0 ? 0 : DivHalfUp(contribution * 10000, gross);
        return new InssResult(
            FormatCents(contribution),
            FormatCents(contributionBase),
            FormatCents(table.Ceiling),
            FormatCents(effectiveRate),
            table.Act);
    }

    /// <summary>Computes monthly withheld IRRF income tax, including automatic simplified discount and Lei nº 15.270/2025 reduction.</summary>
    public static IrpfResult CalculateIrpf(IrpfInput? input)
    {
        const string fn = "payroll.calculateIrpf";
        if (input is null)
        {
            throw BrasilInterfaceException.BadArgument(fn, "fields", "payroll.R1", "fields must be a record");
        }

        Int128 gross = ParseCents(fn, "grossSalary", input.GrossSalary);
        string month = ParseMonth(fn, input.Month);
        Int128? inssOverride = input.Inss is null ? null : ParseCents(fn, "inss", input.Inss);
        Int128 dependents = ParseDependents(fn, input.Dependents);
        Int128 alimony = input.Alimony is null ? 0 : ParseCents(fn, "alimony", input.Alimony);
        Int128 otherDeductions = input.OtherDeductions is null ? 0 : ParseCents(fn, "otherDeductions", input.OtherDeductions);
        Int128 inssCents = inssOverride ?? ComputeInssCents(gross, FindInssTable(fn, month)).Contribution;
        IrpfTable table = FindIrpfTable(fn, month);

        return ComputeIrpf(gross, inssCents, dependents, alimony, otherDeductions, table);
    }

    /// <summary>Computes the monthly employer FGTS deposit (8% standard or 2% apprentice).</summary>
    public static FgtsResult CalculateFgts(FgtsInput? input)
    {
        const string fn = "payroll.calculateFgts";
        if (input is null)
        {
            throw BrasilInterfaceException.BadArgument(fn, "fields", "payroll.R1", "fields must be a record");
        }

        Int128 gross = ParseCents(fn, "grossSalary", input.GrossSalary);
        string category = ParseFgtsCategory(fn, "category", input.Category);
        return ComputeFgts(gross, category);
    }

    /// <summary>Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary.</summary>
    public static SalaryResult CalculateSalary(SalaryInput? input)
    {
        const string fn = "payroll.calculateSalary";
        if (input is null)
        {
            throw BrasilInterfaceException.BadArgument(fn, "fields", "payroll.R1", "fields must be a record");
        }

        Int128 gross = ParseCents(fn, "grossSalary", input.GrossSalary);
        string month = ParseMonth(fn, input.Month);
        Int128 dependents = ParseDependents(fn, input.Dependents);
        Int128 alimony = input.Alimony is null ? 0 : ParseCents(fn, "alimony", input.Alimony);
        Int128 otherDeductions = input.OtherDeductions is null ? 0 : ParseCents(fn, "otherDeductions", input.OtherDeductions);
        string fgtsCategory = ParseFgtsCategory(fn, "fgtsCategory", input.FgtsCategory);

        InssTable inssTable = FindInssTable(fn, month);
        (Int128 inssCents, _) = ComputeInssCents(gross, inssTable);
        IrpfTable irpfTable = FindIrpfTable(fn, month);
        IrpfResult irpfResult = ComputeIrpf(gross, inssCents, dependents, alimony, otherDeductions, irpfTable);
        FgtsResult fgtsResult = ComputeFgts(gross, fgtsCategory);

        Int128 irpfCents = ParseCents(fn, "irpf", irpfResult.Tax);
        Int128 netCents = gross - inssCents - irpfCents;
        return new SalaryResult(
            FormatCents(gross),
            FormatCents(inssCents),
            irpfResult.Tax,
            FormatCents(netCents),
            fgtsResult.Deposit);
    }

    private static Int128 ParseDependents(string fn, long? value)
    {
        if (value is not long dep)
        {
            return 0;
        }

        if (dep < 0)
        {
            throw BrasilInterfaceException.BadArgument(fn, "dependents", "payroll.R5", "dependents must be a non-negative integer");
        }

        return dep;
    }

    private static string ParseFgtsCategory(string fn, string field, string? value)
    {
        string category = value ?? "standard";
        if (category is not ("standard" or "apprentice"))
        {
            throw BrasilInterfaceException.BadArgument(fn, field, "payroll.R6", $"{field} must be 'standard' or 'apprentice'");
        }

        return category;
    }

    private static IrpfResult ComputeIrpf(
        Int128 gross,
        Int128 inssCents,
        Int128 dependents,
        Int128 alimony,
        Int128 otherDeductions,
        IrpfTable table)
    {
        Int128 legalDeductions = inssCents + (dependents * table.DependentDeduction) + alimony + otherDeductions;
        bool usedSimplified = table.SimplifiedDiscount > legalDeductions;
        Int128 deductionUsed = usedSimplified ? table.SimplifiedDiscount : legalDeductions;
        Int128 taxableBase = gross > deductionUsed ? gross - deductionUsed : 0;

        Int128 taxBeforeReduction = 0;
        foreach (IrpfBracket bracket in table.Brackets)
        {
            if (bracket.UpTo is null || taxableBase <= bracket.UpTo.Value)
            {
                Int128 raw = DivHalfUp(taxableBase * bracket.RateBps, 10000) - bracket.Parcel;
                taxBeforeReduction = raw > 0 ? raw : 0;
                break;
            }
        }

        Int128 reduction = 0;
        if (gross <= table.ReductionZeroUpTo)
        {
            reduction = taxBeforeReduction < table.ReductionMax ? taxBeforeReduction : table.ReductionMax;
        }
        else if (gross <= table.ReductionFadeUpTo)
        {
            Int128 interceptScaled = table.ReductionIntercept * table.ReductionSlopeDen;
            Int128 slopeScaled = gross * table.ReductionSlopeNum;
            Int128 rawReduction = DivHalfUp(interceptScaled - slopeScaled, table.ReductionSlopeDen);
            reduction = taxBeforeReduction < rawReduction ? taxBeforeReduction : rawReduction;
        }

        Int128 tax = taxBeforeReduction - reduction;
        return new IrpfResult(
            FormatCents(tax),
            FormatCents(taxBeforeReduction),
            FormatCents(reduction),
            FormatCents(taxableBase),
            FormatCents(deductionUsed),
            usedSimplified,
            table.Act);
    }

    private static FgtsResult ComputeFgts(Int128 gross, string category)
    {
        Int128 ratePct = category == "apprentice" ? 2 : 8;
        Int128 deposit = (gross * ratePct) / 100;
        return new FgtsResult(FormatCents(deposit), FormatCents(ratePct * 100), FgtsAct);
    }

    private static Int128 ParseCents(string fn, string field, string? value)
    {
        if (value is null || !DecimalPattern.IsMatch(value))
        {
            throw BrasilInterfaceException.BadArgument(
                fn,
                field,
                "payroll.R1",
                $"{field} must be a non-negative decimal with at most 2 decimal places");
        }

        int dot = value.IndexOf('.', StringComparison.Ordinal);
        if (dot < 0)
        {
            return Int128.Parse(value, NumberStyles.None, CultureInfo.InvariantCulture) * 100;
        }

        Int128 intPart = Int128.Parse(value.AsSpan(0, dot), NumberStyles.None, CultureInfo.InvariantCulture);
        ReadOnlySpan<char> fracSpan = value.AsSpan(dot + 1);
        Int128 frac = Int128.Parse(fracSpan, NumberStyles.None, CultureInfo.InvariantCulture);
        if (fracSpan.Length == 1)
        {
            frac *= 10;
        }

        return (intPart * 100) + frac;
    }

    private static string FormatCents(Int128 cents)
    {
        Int128 intPart = cents / 100;
        Int128 fracPart = cents % 100;
        return string.Concat(
            intPart.ToString(CultureInfo.InvariantCulture),
            ".",
            fracPart.ToString("00", CultureInfo.InvariantCulture));
    }

    private static Int128 DivHalfUp(Int128 num, Int128 den) => (num + (den / 2)) / den;

    private static string ParseMonth(string fn, string? value)
    {
        if (value is null || !MonthPattern.IsMatch(value))
        {
            throw BrasilInterfaceException.BadArgument(fn, "month", "payroll.R2", "month must be in YYYY-MM format");
        }

        return value;
    }

    private static InssTable FindInssTable(string fn, string month)
    {
        foreach (InssTable table in InssTables)
        {
            if (string.CompareOrdinal(month, table.ValidFrom) >= 0 && string.CompareOrdinal(month, table.ValidUntil) <= 0)
            {
                return table;
            }
        }

        throw new BrasilInterfaceException(ErrorKind.OutOfRange, fn, "payroll.R3", $"{fn}: no official INSS table for month {month}");
    }

    private static IrpfTable FindIrpfTable(string fn, string month)
    {
        foreach (IrpfTable table in IrpfTables)
        {
            if (string.CompareOrdinal(month, table.ValidFrom) >= 0 && string.CompareOrdinal(month, table.ValidUntil) <= 0)
            {
                return table;
            }
        }

        throw new BrasilInterfaceException(ErrorKind.OutOfRange, fn, "payroll.R3", $"{fn}: no official IRPF table for month {month}");
    }

    private static (Int128 Contribution, Int128 Base) ComputeInssCents(Int128 grossCents, InssTable table)
    {
        Int128 contributionBase = grossCents < table.Ceiling ? grossCents : table.Ceiling;
        Int128 total = 0;
        foreach (InssBracket bracket in table.Brackets)
        {
            if (contributionBase > bracket.Lo)
            {
                Int128 upper = contributionBase < bracket.Hi ? contributionBase : bracket.Hi;
                Int128 slice = upper - bracket.Lo;
                total += (slice * bracket.RateBps) / 10000;
            }
        }

        return (total, contributionBase);
    }
}
