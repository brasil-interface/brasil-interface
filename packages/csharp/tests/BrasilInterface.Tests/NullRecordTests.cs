using Xunit;

namespace BrasilInterface.Tests;

/// <summary>A null record raises the error of the library, never another exception (C-ERR-6). The Pix rules also name its kind and rule.</summary>
public class NullRecordTests
{
    [Fact]
    public void PixAutomatic()
    {
        Refused.Argument("pixAutomatic.buildRecurrence", "fields", "pixAutomatic.R3", () => BrasilInterface.PixAutomatic.BuildRecurrence(null));
        Refused.Argument("pixAutomatic.buildConfirmation", "fields", "pixAutomatic.R3", () => BrasilInterface.PixAutomatic.BuildConfirmation(null));
        Refused.Argument("pixAutomatic.buildCharge", "fields", "pixAutomatic.R3", () => BrasilInterface.PixAutomatic.BuildCharge(null));
    }

    [Fact]
    public void PixRefund() =>
        Refused.Argument("pixPayment.buildRefund", "fields", "pixPayment.R1", () => PixPayment.BuildRefund(null));

    [Fact]
    public void Others()
    {
        Assert.Throws<BrasilInterfaceException>(() => Freight.Calculate(null));
        Assert.Throws<BrasilInterfaceException>(() => IbsCbs.Calculate(null));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateInss(null));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateIrpf(null));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateFgts(null));
        Assert.Throws<BrasilInterfaceException>(() => Payroll.CalculateSalary(null));
        Assert.Throws<BrasilInterfaceException>(() => Termination.Calculate(null));
    }
}
