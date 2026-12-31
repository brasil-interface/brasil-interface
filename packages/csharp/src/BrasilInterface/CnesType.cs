namespace BrasilInterface;

/// <summary>Result of <see cref="CnesType.Get"/>: a canonical 2-digit CNES facility type code and its verbatim description (cnesType.R2, R3).</summary>
public sealed record CnesTypeInfo(string Code, string Description);

/// <summary>CNES health facility types: 39 codes from the Ministério da Saúde Open Data API (cnesType.R1 to R4).</summary>
public static class CnesType
{
    private static readonly Shape ShapeOf = new("", false, Digits.Decimal, [1, 2]);

    private static readonly Lazy<IReadOnlyList<CnesTypeInfo>> Rows = new(() =>
        CnesTypeCnesTypeData.Rows
            .Split('\n', StringSplitOptions.RemoveEmptyEntries)
            .Select(line => line.Split('|'))
            .Select(cells => new CnesTypeInfo(cells[0], cells[1]))
            .ToList()
            .AsReadOnly());

    /// <summary>True when the value is one of the 39 CNES facility type codes after left-zero-padding (cnesType.R1, R2). Never throws.</summary>
    public static bool IsValid(string? value) => Get(value) is not null;

    /// <summary>
    /// The record of a CNES facility type code, or null when the value is not in the bundled table (C-NULL-1).
    /// 1-digit ASCII values are left-zero-padded to 2 digits (cnesType.R1). Never throws.
    /// </summary>
    public static CnesTypeInfo? Get(string? value)
    {
        if (Normalise.Canonical(value, ShapeOf) is not { } raw)
        {
            return null;
        }

        string code = raw.PadLeft(2, '0');
        return Rows.Value.FirstOrDefault(row => row.Code == code);
    }

    /// <summary>All 39 CNES facility type records, in ascending code order (cnesType.R4).</summary>
    public static IReadOnlyList<CnesTypeInfo> List() => Rows.Value;
}
