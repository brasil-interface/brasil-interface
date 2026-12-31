namespace BrasilInterface;

/// <summary>A court or body (court.R6): Branch is the J, Court is the TR, and Code is both, with no separator.</summary>
public sealed record CourtInfo(string Code, string Branch, string Court, string Acronym, string Name);

/// <summary>Courts by the J.TR code of the CNJ case number: 107 codes, with name and acronym (court.R1 to R7).</summary>
public static class Court
{
    private static readonly Shape ShapeOf = new(".- ", false, Digits.Decimal, [3], "court.R4");

    private static readonly Lazy<IReadOnlyList<CourtInfo>> Rows = new(() =>
        CourtCourtData.Rows
            .Split('\n', StringSplitOptions.RemoveEmptyEntries)
            .Select(line => line.Split('|'))
            .Select(cells => new CourtInfo(cells[0], cells[1], cells[2], cells[3], cells[4]))
            .ToList());

    /// <summary>True when the value is one of the 107 codes (court.R5). Never throws.</summary>
    public static bool IsValid(string? value) => Get(value) is not null;

    /// <summary>The court of a J.TR code, or null when it is not one of the 107 codes (court.R6, C-NULL-1). Never throws.</summary>
    public static CourtInfo? Get(string? value) =>
        Normalise.Canonical(value, ShapeOf) is { } code
            ? Rows.Value.FirstOrDefault(row => row.Code == code)
            : null;

    /// <summary>The 107 courts and bodies, in ascending code order (court.R7).</summary>
    public static IReadOnlyList<CourtInfo> List() => Rows.Value;
}
