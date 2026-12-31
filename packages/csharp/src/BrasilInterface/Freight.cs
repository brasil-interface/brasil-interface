using System.Globalization;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>A trip for <see cref="Freight.Calculate"/>.</summary>
public sealed record FreightInput
{
    /// <summary>The day of the trip, <c>YYYY-MM-DD</c> (freight.R1).</summary>
    public required string Date { get; init; }

    /// <summary>The ANTT table: <c>A</c>, <c>B</c>, <c>C</c> or <c>D</c> (freight.R5).</summary>
    public required string Table { get; init; }

    /// <summary>The cargo type, like <c>granel_solido</c> (freight.R5).</summary>
    public required string Cargo { get; init; }

    /// <summary>Every axle of the vehicle combination, 2 or more (freight.R4).</summary>
    public required long Axles { get; init; }

    /// <summary>The loaded distance, like <c>"300"</c> or <c>"123.4"</c> (freight.R2).</summary>
    public required string DistanceKm { get; init; }

    /// <summary>The distance of the empty return, when its payment is due (freight.R2).</summary>
    public string? EmptyReturnKm { get; init; }
}

/// <summary>
/// What <see cref="Freight.Calculate"/> returns: the floor in reais, the distance coefficient (reais per kilometre), the loading and
/// unloading coefficient (reais), the axle column used, which can differ from the count asked (freight.R4), and the official act of
/// the table with its first and last days.
/// </summary>
public sealed record FreightResult(string Floor, string Ccd, string Cc, long Axles, string Act, string ValidFrom, string ValidUntil);

/// <summary>Minimum freight floor of a full-load truck trip, by the ANTT tables (freight.R1 to R7).</summary>
public static class Freight
{
    private const string FN = "freight.calculate";

    /// <summary>One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01.</summary>
    private const long Cent = 10_000_000;
    private static readonly Regex Distance = new(@"\A(?<whole>[0-9]{1,6})(?:\.(?<places>[0-9]{1,3}))?\z", RegexOptions.CultureInvariant);

    /// <summary>One row of the table; the cells are split from the raw text on first use.</summary>
    private sealed record Row(string ValidFrom, string ValidUntil, string Act, string Table, string Cargo, long Axles, string Ccd, string Cc);

    private static readonly Lazy<IReadOnlyList<Row>> Rows = new(() =>
        FreightFreightData.Rows
            .Split('\n', StringSplitOptions.RemoveEmptyEntries)
            .Select(line => line.Split('|'))
            .Select(c => new Row(c[0], c[1], c[2], c[3], c[4], long.Parse(c[5], CultureInfo.InvariantCulture), c[6], c[7]))
            .ToList());

    /// <summary>
    /// The minimum price of a full-load truck trip, by the ANTT table in force on the day (freight.R3, R6).
    /// The toll is not part of it and is paid on top.
    /// Throws <see cref="BrasilInterfaceException"/>: invalid_input for a bad date, out_of_range for a day with no official table in this
    /// version, invalid_argument for any other bad field.
    /// </summary>
    public static FreightResult Calculate(FreightInput? fields)
    {
        if (fields is null)
        {
            throw BrasilInterfaceException.BadArgument(FN, "fields", "freight.R1", "fields is required");
        }

        if (IsoDate.ParseDay(fields.Date) is null)
        {
            throw new BrasilInterfaceException(ErrorKind.InvalidInput, FN, "freight.R1", $"{FN}: date is not a real YYYY-MM-DD day");
        }

        long loaded = MetresOf(fields.DistanceKm) ?? 0;
        if (loaded == 0)
        {
            throw BrasilInterfaceException.BadArgument(FN, "distanceKm", "freight.R2", "distanceKm must be above zero, like 123.4");
        }

        long empty = MetresOf(fields.EmptyReturnKm ?? "0")
            ?? throw BrasilInterfaceException.BadArgument(FN, "emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4");
        Row row = RowFor(fields);

        // At most 999,999.999 km each way, so the sum stays far below the 64-bit limit.
        long sum = (((loaded * 100) + (empty * 92)) * UnitsOf(row.Ccd)) + (UnitsOf(row.Cc) * Cent);
        long cents = (sum + (Cent / 2)) / Cent;
        string floor = string.Create(CultureInfo.InvariantCulture, $"{cents / 100}.{cents % 100:00}");
        return new FreightResult(floor, row.Ccd, row.Cc, row.Axles, row.Act, row.ValidFrom, row.ValidUntil);
    }

    /// <summary>A distance in metres (R2), or null when it is not one.</summary>
    private static long? MetresOf(string? value)
    {
        Match match = Distance.Match(value ?? "");
        return match.Success
            ? long.Parse(match.Groups["whole"].Value + match.Groups["places"].Value.PadRight(3, '0'), CultureInfo.InvariantCulture)
            : null;
    }

    /// <summary>A coefficient of the table in units of its last place.</summary>
    private static long UnitsOf(string coefficient) =>
        long.Parse(coefficient.Replace(".", "", StringComparison.Ordinal), CultureInfo.InvariantCulture);

    /// <summary>The coefficients in force on the day for the vehicle and the cargo (R3 to R5).</summary>
    private static Row RowFor(FreightInput fields)
    {
        List<Row> inForce = Rows.Value
            .Where(r => string.CompareOrdinal(r.ValidFrom, fields.Date) <= 0 && string.CompareOrdinal(fields.Date, r.ValidUntil) <= 0)
            .ToList();
        if (inForce.Count == 0)
        {
            throw new BrasilInterfaceException(ErrorKind.OutOfRange, FN, "freight.R3", $"{FN}: no official table for this date in this version");
        }

        if (fields.Axles < 2)
        {
            throw BrasilInterfaceException.BadArgument(FN, "axles", "freight.R4", "axles must be a whole number, 2 or more");
        }

        List<Row> ofTable = inForce.Where(r => r.Table == fields.Table).ToList();
        if (ofTable.Count == 0)
        {
            throw BrasilInterfaceException.BadArgument(FN, "table", "freight.R5", "table must be A, B, C or D");
        }

        List<Row> ofCargo = ofTable.Where(r => r.Cargo == fields.Cargo).ToList();
        if (ofCargo.Count == 0)
        {
            throw BrasilInterfaceException.BadArgument(FN, "cargo", "freight.R5", "unknown cargo type");
        }

        // From fewer to more axles: the last column up to the count asked, or else the first one (R4).
        return ofCargo.FindLast(r => r.Axles <= fields.Axles) ?? ofCargo[0];
    }
}
