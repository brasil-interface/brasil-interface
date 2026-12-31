using Xunit;

namespace BrasilInterface.Tests;

/// <summary>A null record is a wrong argument, named with the first rule of its function (C-ERR-3, C-ERR-6).</summary>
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
    public void Others()
    {
        Refused.Argument("pixPayment.buildRefund", "fields", "pixPayment.R1", () => PixPayment.BuildRefund(null));
        Refused.Argument("freight.calculate", "fields", "freight.R1", () => Freight.Calculate(null));
        Refused.Argument("ibsCbs.calculate", "fields", "ibsCbs.R1", () => IbsCbs.Calculate(null));
    }
}
