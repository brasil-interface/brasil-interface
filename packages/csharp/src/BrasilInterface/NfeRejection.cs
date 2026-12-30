namespace BrasilInterface;

/// <summary>
/// Result of <see cref="NfeRejection.Get"/>: the code, category (processing, rejected, or denied), official
/// message, and optional actionable fix guidance (nfeRejection.R2, R3).
/// </summary>
public sealed record NfeRejectionInfo(string Code, string Category, string Message, string? Fix);

/// <summary>
/// NF-e/NFC-e SEFAZ status and rejection codes (cStat): 3 or 4 digits, 1,113 codes from MOC 7.0 Anexo I and in-force
/// NTs through 2026-12-24 (including NT 2025.002 v1.62) (nfeRejection.R1 to R3).
/// </summary>
public static class NfeRejection
{
    private static readonly Shape ShapeOf = new(" ", false, Digits.Decimal, [3, 4]);

    /// <summary>One row of the table; the cells are split from the raw text on first use.</summary>
    private sealed record Row(string Code, string Category, string Message, string? Fix);

    private static readonly Lazy<IReadOnlyList<Row>> Rows = new(() =>
        NfeRejectionNfeRejectionData.Rows
            .Split('\n', StringSplitOptions.RemoveEmptyEntries)
            .Select(line => line.Split('|'))
            .Select(cells => new Row(cells[0], cells[1], cells[2], Normalise.NullIfEmpty(cells[3])))
            .ToList());

    /// <summary>
    /// True when the value is one of the 1,113 codes of the bundled table, after the shape check (nfeRejection.R2).
    /// False can also mean a newer SEFAZ code not yet in the bundled table.
    /// </summary>
    public static bool IsValid(string? value) => Get(value) is not null;

    /// <summary>
    /// The record of a code, or null when the value is not in the bundled table (C-NULL-1).
    /// Null can also mean a newer SEFAZ code not yet in the bundled table. Never throws.
    /// </summary>
    public static NfeRejectionInfo? Get(string? value)
    {
        if (Normalise.Canonical(value, ShapeOf) is not { } code)
        {
            return null;
        }

        return Rows.Value.FirstOrDefault(row => row.Code == code) is { } row
            ? new NfeRejectionInfo(row.Code, row.Category, row.Message, row.Fix)
            : null;
    }
}
