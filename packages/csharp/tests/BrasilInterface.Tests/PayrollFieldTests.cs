using Xunit;

namespace BrasilInterface.Tests;

/// <summary>Every wrong field of a payroll record names itself and its rule (payroll.R1 to R6, C-ERR-3).</summary>
public class PayrollFieldTests
{
    private const string Inss = "payroll.calculateInss";
    private const string Irpf = "payroll.calculateIrpf";
    private const string Fgts = "payroll.calculateFgts";
    private const string Salary = "payroll.calculateSalary";

    private static readonly SalaryInput GoodSalary = new() { GrossSalary = "6000.00", Month = "2026-06" };

    private static void BadSalary(string field, string rule, SalaryInput? input) =>
        Refused.Argument(Salary, field, rule, () => Payroll.CalculateSalary(input));

    [Fact]
    public void ANullRecordNamesTheRecord()
    {
        Refused.Argument(Inss, "fields", "payroll.R1", () => Payroll.CalculateInss(null));
        Refused.Argument(Irpf, "fields", "payroll.R1", () => Payroll.CalculateIrpf(null));
        Refused.Argument(Fgts, "fields", "payroll.R1", () => Payroll.CalculateFgts(null));
        BadSalary("fields", "payroll.R1", null);
    }

    [Fact]
    public void AWrongSalaryOrMonthNamesItself()
    {
        Refused.Argument(Inss, "grossSalary", "payroll.R1", () => Payroll.CalculateInss(new() { GrossSalary = "-1", Month = "2026-06" }));
        Refused.Argument(Inss, "month", "payroll.R2", () => Payroll.CalculateInss(new() { GrossSalary = "1", Month = "2026-6" }));
        Refused.Argument(Irpf, "grossSalary", "payroll.R1", () => Payroll.CalculateIrpf(new() { GrossSalary = "1.234", Month = "2026-06" }));
        Refused.Argument(Irpf, "month", "payroll.R2", () => Payroll.CalculateIrpf(new() { GrossSalary = "1", Month = "2026-00" }));
        Refused.Argument(Irpf, "inss", "payroll.R1", () => Payroll.CalculateIrpf(new() { GrossSalary = "1", Month = "2026-06", Inss = "" }));
        Refused.Argument(Fgts, "grossSalary", "payroll.R1", () => Payroll.CalculateFgts(new() { GrossSalary = "01" }));
        BadSalary("grossSalary", "payroll.R1", GoodSalary with { GrossSalary = "1000000000000000" });
        BadSalary("month", "payroll.R2", GoodSalary with { Month = "2026-13" });
        BadSalary("alimony", "payroll.R1", GoodSalary with { Alimony = "x" });
        BadSalary("otherDeductions", "payroll.R1", GoodSalary with { OtherDeductions = "x" });
    }

    [Fact]
    public void AMonthWithoutATableIsOutOfRangeWhateverTheInss()
    {
        BrasilInterfaceException error = Assert.Throws<BrasilInterfaceException>(
            () => Payroll.CalculateIrpf(new() { GrossSalary = "6000.00", Month = "2027-01", Inss = "600.00" }));
        Assert.Equal((ErrorKind.OutOfRange, Irpf, "payroll.R3"), (error.Kind, error.Function, error.Rule));
    }
}
