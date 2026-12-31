using Xunit;

namespace BrasilInterface.Tests;

/// <summary>freight: the floor, the empty return, the axle columns, half-up rounding, and each refusal in rule order.</summary>
public class FreightTests
{
    private static readonly FreightInput Trip = new()
    {
        Date = "2026-10-15",
        Table = "A",
        Cargo = "granel_solido",
        Axles = 7,
        DistanceKm = "300",
    };

    [Fact]
    public void GivesTheFloorAndTheCoefficientsUsed() =>
        Assert.Equal(
            new FreightResult("3289.82", "8.2316", "820.34", 7, "Portaria SUROC nº 22/2026", "2026-09-30", "2027-01-20"),
            Freight.Calculate(Trip));

    [Theory]
    [InlineData("300", "5561.74")]
    [InlineData("0", "3289.82")]
    [InlineData(null, "3289.82")]
    public void AddsThePaymentOfAnEmptyReturn(string? emptyReturnKm, string floor) =>
        Assert.Equal(floor, Freight.Calculate(Trip with { EmptyReturnKm = emptyReturnKm }).Floor);

    [Fact]
    public void RoundsATieUp() =>
        Assert.Equal("709.91", Freight.Calculate(Trip with { Axles = 3, DistanceKm = "30" }).Floor);

    [Fact]
    public void TakesTheLongestDistancesWithoutOverflow() =>
        Assert.Equal(
            "15805492.32",
            Freight.Calculate(Trip with { DistanceKm = "999999.999", EmptyReturnKm = "999999.999" }).Floor);

    [Theory]
    [InlineData(2, 2)]
    [InlineData(8, 7)]
    [InlineData(9, 9)]
    [InlineData(12, 9)]
    [InlineData(long.MaxValue, 9)]
    public void UsesTheNearestAxleColumn(long axles, long column) =>
        Assert.Equal(column, Freight.Calculate(Trip with { Axles = axles }).Axles);

    [Fact]
    public void UsesAFilledCellForABlankOne()
    {
        Assert.Equal(4, Freight.Calculate(Trip with { Table = "B", Axles = 3 }).Axles);
        Assert.Equal(6, Freight.Calculate(Trip with { Cargo = "carga_granel_pressurizada" }).Axles);
    }

    [Theory]
    [InlineData("2026-09-30")]
    [InlineData("2027-01-20")]
    public void TakesTheFirstAndTheLastDayOfTheTable(string date) =>
        Assert.Equal("3289.82", Freight.Calculate(Trip with { Date = date }).Floor);

    [Theory]
    [InlineData("2026-02-30")]
    [InlineData(null)]
    public void RefusesABadDate(string? date) =>
        Refuses(Trip with { Date = date!, DistanceKm = "0" }, ErrorKind.InvalidInput, "freight.R1", null);

    [Theory]
    [InlineData("2026-09-29")]
    [InlineData("2027-01-21")]
    public void RefusesADayWithNoTable(string date) =>
        Refuses(Trip with { Date = date, Axles = 1 }, ErrorKind.OutOfRange, "freight.R3", null);

    [Theory]
    [InlineData("0")]
    [InlineData("0.000")]
    [InlineData("-1")]
    [InlineData("1234567")]
    [InlineData("1.2345")]
    [InlineData("300\n")]
    [InlineData(null)]
    public void RefusesABadDistance(string? distanceKm) =>
        Refuses(
            Trip with { DistanceKm = distanceKm!, EmptyReturnKm = "-1", Date = "2026-09-29" },
            ErrorKind.InvalidArgument,
            "freight.R2",
            "distanceKm");

    [Theory]
    [InlineData("-1")]
    [InlineData("")]
    public void RefusesABadEmptyReturn(string emptyReturnKm) =>
        Refuses(
            Trip with { EmptyReturnKm = emptyReturnKm, Date = "2026-09-29" },
            ErrorKind.InvalidArgument,
            "freight.R2",
            "emptyReturnKm");

    [Fact]
    public void RefusesABadVehicleOrCargoInRuleOrder()
    {
        Refuses(Trip with { Axles = 1, Table = "E" }, ErrorKind.InvalidArgument, "freight.R4", "axles");
        Refuses(Trip with { Table = "E", Cargo = "madeira" }, ErrorKind.InvalidArgument, "freight.R5", "table");
        Refuses(Trip with { Table = "B", Cargo = "madeira", Axles = 3 }, ErrorKind.InvalidArgument, "freight.R5", "cargo");
    }

    [Fact]
    public void RefusesNoRecord() => Refuses(null, ErrorKind.InvalidArgument, "freight.R1", "fields");

    private static void Refuses(FreightInput? fields, ErrorKind kind, string rule, string? field)
    {
        var ex = Assert.Throws<BrasilInterfaceException>(() => Freight.Calculate(fields));
        Assert.Equal((kind, "freight.calculate", rule, field), (ex.Kind, ex.Function, ex.Rule, ex.Field));
    }
}
