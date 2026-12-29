using Xunit;

namespace BrasilInterface.Tests;

/// <summary>rent.adjust: the product of the monthly changes, the rounding, the order of the checks, and the limit of each raise.</summary>
public class RentTests
{
    private static readonly string[] Flat = Enumerable.Repeat("0.00", 12).ToArray();

    private static BrasilInterfaceException Thrown(Action action) => Assert.Throws<BrasilInterfaceException>(action);

    [Fact]
    public void MultipliesTheMonthlyChangesAndRoundsHalfUp()
    {
        Assert.Equal(
            new RentAdjustment("1126.83", "1.12682503"),
            Rent.Adjust("1000.00", Enumerable.Repeat("1", 12).ToArray()));
        Assert.Equal("1.01", Rent.Adjust("1.00", ["0.5", .. Flat.Skip(1)]).Amount);
    }

    [Fact]
    public void LowersTheRentWhenTheIndexFalls() =>
        Assert.Equal("900.00", Rent.Adjust("1000.00", ["-10", .. Flat.Skip(1)]).Amount);

    [Fact]
    public void ChecksTheChangesThenTheAmountThenTheLimit()
    {
        Assert.Equal("rent.R2", Thrown(() => Rent.Adjust("x", ["x"])).Rule);
        Assert.Equal("rent.R3", Thrown(() => Rent.Adjust("x", [])).Rule);
        Assert.Equal("rent.R1", Thrown(() => Rent.Adjust("x", Flat)).Rule);
        Assert.Equal("rent.R8", Thrown(() => Rent.Adjust("1000000000000.00", ["-50", .. Flat.Skip(1)])).Rule);
        Assert.Equal("rent.R8", Thrown(() => Rent.Adjust("999999999999.99", ["0.01", .. Flat.Skip(1)])).Rule);
    }

    [Fact]
    public void ANullListIsRentR2ForTheField()
    {
        BrasilInterfaceException e = Thrown(() => Rent.Adjust("1000.00", null));
        Assert.Equal("rent.R2", e.Rule);
        Assert.Equal("monthlyRates", e.Field);
    }

    [Fact]
    public void ANullAmountIsRentR1()
    {
        Assert.Equal("rent.R1", Thrown(() => Rent.Adjust(null, Flat)).Rule);
    }

    [Fact]
    public void RefusesMoreThan600Months() =>
        Assert.Equal("rent.R3", Thrown(() => Rent.Adjust("1000.00", Enumerable.Repeat("0.01", 601).ToArray())).Rule);

    [Theory]
    [InlineData(null)]
    [InlineData("-100")]
    [InlineData("-100.5")]
    [InlineData("0.52\n")]
    [InlineData("\u0661.00")]
    [InlineData("1234")]
    [InlineData("0.12345678901")]
    [InlineData("")]
    public void RefusesAChangeThatIsNotAPercentAboveMinusOneHundred(string? rate)
    {
        string[] rates = ["0.52", .. Flat.Skip(1)];
        rates[0] = rate!;
        Assert.Equal("rent.R2", Thrown(() => Rent.Adjust("1000.00", rates)).Rule);
    }
}
