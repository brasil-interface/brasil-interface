using Xunit;

namespace BrasilInterface.Tests;

/// <summary>ibsCbs: effective rate, CBS/IBS calculation, HALF_EVEN rounding, and range checks.</summary>
public class IbsCbsTests
{
    [Theory]
    [InlineData(9000, 0, 9000)]
    [InlineData(9000, 600_000, 3600)]
    [InlineData(3, 500_000, 2)]
    [InlineData(5, 500_000, 2)]
    [InlineData(1, 300_000, 1)]
    [InlineData(9000, 1_000_000, 0)]
    public void EffectiveRateComputesReductionWithHalfEvenRounding(long nominal, long reduction, long expected) =>
        Assert.Equal(expected, IbsCbs.EffectiveRate(nominal, reduction));

    [Theory]
    [InlineData(-1, 0)]
    [InlineData(0, -1)]
    [InlineData(1_000_001, 0)]
    [InlineData(0, 1_000_001)]
    public void EffectiveRateRejectsOutOfRangeValues(long nominal, long reduction)
    {
        var ex = Assert.Throws<BrasilInterfaceException>(() => IbsCbs.EffectiveRate(nominal, reduction));
        Assert.Equal(ErrorKind.InvalidInput, ex.Kind);
        Assert.Equal("ibsCbs.effectiveRate", ex.Function);
        Assert.Equal("ibsCbs.R1", ex.Rule);
    }

    [Fact]
    public void CalculateComputesAmountsAndTotals()
    {
        Assert.Equal(
            new IbsCbsResult(900, 100, 0, 100, 1000),
            IbsCbs.Calculate(new IbsCbsInput(100_000, 9000, 1000, 0, 0)));
        Assert.Equal(
            new IbsCbsResult(3520, 4400, 2680, 7080, 10_600),
            IbsCbs.Calculate(new IbsCbsInput(100_000, 88_000, 110_000, 67_000, 600_000)));
    }

    [Fact]
    public void CalculateHandlesLargeBaseWithoutOverflow()
    {
        const long baseCents = 1_000_000_000_000_000L;
        Assert.Equal(
            new IbsCbsResult(9_000_000_000_000L, 1_000_000_000_000L, 0L, 1_000_000_000_000L, 10_000_000_000_000L),
            IbsCbs.Calculate(new IbsCbsInput(baseCents, 9000, 1000, 0, 0)));
    }

    [Fact]
    public void CalculateRejectsNullInput()
    {
        var ex = Assert.Throws<BrasilInterfaceException>(() => IbsCbs.Calculate(null));
        Assert.Equal(ErrorKind.InvalidArgument, ex.Kind);
        Assert.Equal("ibsCbs.calculate", ex.Function);
        Assert.Equal("ibsCbs.R1", ex.Rule);
        Assert.Equal("fields", ex.Field);
    }

    [Theory]
    [InlineData(-1, 9000, 1000, 0, 0)]
    [InlineData(100_000, -1, 1000, 0, 0)]
    [InlineData(100_000, 9000, 1_000_001, 0, 0)]
    [InlineData(100_000, 9000, 1000, -1, 0)]
    [InlineData(100_000, 9000, 1000, 0, 1_000_001)]
    public void CalculateRejectsInvalidInputs(long baseCents, long cbsRate, long ibsUfRate, long ibsMunRate, long reductionRate)
    {
        var input = new IbsCbsInput(baseCents, cbsRate, ibsUfRate, ibsMunRate, reductionRate);
        var ex = Assert.Throws<BrasilInterfaceException>(() => IbsCbs.Calculate(input));
        Assert.Equal(ErrorKind.InvalidInput, ex.Kind);
        Assert.Equal("ibsCbs.calculate", ex.Function);
        Assert.Equal("ibsCbs.R1", ex.Rule);
    }
}
