using System.Text.Json;
using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>One classification filter passed in <see cref="SidraQuery.Classifications"/> (<c>ibgeSidra.R1</c>, <c>R2</c>).</summary>
public sealed record SidraClassificationFilter(string Id, string Categories);

/// <summary>Query parameters for an IBGE SIDRA aggregate table (<c>ibgeSidra.R1</c>, <c>R2</c>).</summary>
public sealed record SidraQuery(
    string Table,
    string TerritoryLevel,
    string Territory,
    string Variable,
    string Period,
    IReadOnlyList<SidraClassificationFilter>? Classifications = null);

/// <summary>One classification dimension returned on a SIDRA data row (<c>ibgeSidra.R4</c>).</summary>
public sealed record SidraCategory(string Classification, string Code, string Name);

/// <summary>One data row returned by IBGE SIDRA (<c>ibgeSidra.R4</c>, <c>R5</c>).</summary>
public sealed record SidraValue(
    string LevelCode,
    string LevelName,
    string TerritoryCode,
    string TerritoryName,
    string VariableCode,
    string VariableName,
    string PeriodCode,
    string PeriodName,
    string? UnitCode,
    string? UnitName,
    IReadOnlyList<SidraCategory> Classifications,
    string? Value,
    string? Status,
    string? RangeCode);

/// <summary>IBGE SIDRA aggregate tables client (<c>ibgeSidra.R1</c> to <c>R8</c>).</summary>
public static class IbgeSidra
{
    private const string Fn = "ibgeSidra.query";
    private const string DefaultRoot = "https://apisidra.ibge.gov.br";
    private const int MaxClassifications = 10;
    private const string HeaderNc = "Nível Territorial (Código)";
    private const string HeaderV = "Valor";
    private static readonly Regex DigitsRe = new(@"\A[0-9]+\z", RegexOptions.CultureInvariant);
    private static readonly Regex TerritoryRe = new(@"\A(?:all|[0-9]+(?:[,-][0-9]+)*)\z", RegexOptions.CultureInvariant);
    private static readonly Regex VariableRe = new(@"\A(?:all|allxp|[0-9]+(?:,[0-9]+)*)\z", RegexOptions.CultureInvariant);
    private static readonly Regex PeriodRe = new(@"\A(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)\z", RegexOptions.CultureInvariant);
    private static readonly Regex DecimalRe = new(@"\A-?[0-9]+(?:\.[0-9]+)?\z", RegexOptions.CultureInvariant);
    private static readonly Regex RangeCodeRe = new(@"\A[A-WY-Z]\z", RegexOptions.CultureInvariant);
    private static readonly Regex DimNameRe = new(@"\AD([0-9]+)N\z", RegexOptions.CultureInvariant);
    private static readonly Dictionary<string, string> SpecialMarks = new(StringComparer.Ordinal)
    {
        ["-"] = "zero",
        [".."] = "not_applicable",
        ["..."] = "not_available",
        ["X"] = "suppressed",
    };

    /// <summary>Queries an IBGE SIDRA aggregate table with default client options.</summary>
    public static Task<IReadOnlyList<SidraValue>> QueryAsync(SidraQuery? query) =>
        QueryAsync(query, null);

    /// <summary>Queries an IBGE SIDRA aggregate table with custom client options.</summary>
    public static Task<IReadOnlyList<SidraValue>> QueryAsync(SidraQuery? query, ClientOptions? options) =>
        QueryAsync(query, options, Http.Shared);

    /// <summary>Queries an IBGE SIDRA aggregate table with default client options and cancellation.</summary>
    public static Task<IReadOnlyList<SidraValue>> QueryAsync(SidraQuery? query, CancellationToken cancellationToken = default) =>
        QueryAsync(query, null, cancellationToken);

    /// <summary>Queries an IBGE SIDRA aggregate table with custom client options and cancellation.</summary>
    public static Task<IReadOnlyList<SidraValue>> QueryAsync(SidraQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        QueryAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<SidraValue>> QueryAsync(
        SidraQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(Fn, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, "query", "ibgeSidra.R1", "query must be an object");
        }

        string table = CheckText("table", query.Table, DigitsRe);
        string level = CheckText("territoryLevel", query.TerritoryLevel, DigitsRe);
        string territory = CheckText("territory", query.Territory, TerritoryRe);
        string variable = CheckText("variable", query.Variable, VariableRe);
        string period = CheckText("period", query.Period, PeriodRe);
        IReadOnlyList<SidraClassificationFilter> filters = query.Classifications ?? [];
        if (filters.Count > MaxClassifications)
        {
            throw BrasilInterfaceApiException.BadArgument(
                Fn, "classifications", "ibgeSidra.R2", $"classifications accepts at most {MaxClassifications} entries");
        }

        string encodedPeriod = period.Replace(" ", "%20", StringComparison.Ordinal);
        string path = $"/values/t/{table}/n{level}/{territory}/v/{variable}/p/{encodedPeriod}";
        foreach (SidraClassificationFilter? filter in filters)
        {
            if (filter is null)
            {
                throw BrasilInterfaceApiException.BadArgument(Fn, "classifications", "ibgeSidra.R1", "entry must be an object");
            }

            string cid = CheckText("id", filter.Id, DigitsRe);
            string cats = CheckText("categories", filter.Categories, TerritoryRe);
            path += $"/c{cid}/{cats}";
        }

        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, new Refusal("query", "ibgeSidra.R6"), notFoundRule: "ibgeSidra.R6").ConfigureAwait(false);
        return ParseBody(body);
    }

    private static string CheckText(string field, string? value, Regex pattern)
    {
        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, field, "ibgeSidra.R1", $"{field} must be valid text");
        }

        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, field, "ibgeSidra.R1", $"{field} is over 256 code points");
        }

        string text = Text.Trimmed(value);
        if (text.Length == 0)
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, field, "ibgeSidra.R1", $"{field} is empty");
        }

        if (!pattern.IsMatch(text))
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, field, "ibgeSidra.R2", $"{field} has an invalid SIDRA value");
        }

        return text;
    }

    private static string ReqStr(JsonElement row, string key)
    {
        if (row.TryGetProperty(key, out JsonElement prop) && prop.ValueKind == JsonValueKind.String)
        {
            return prop.GetString()!;
        }

        throw Item.Mismatch(Fn);
    }

    private static string? OptStr(JsonElement row, string key)
    {
        if (!row.TryGetProperty(key, out JsonElement prop) || prop.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        if (prop.ValueKind == JsonValueKind.String)
        {
            string s = prop.GetString()!;
            return s.Length == 0 ? null : s;
        }

        throw Item.Mismatch(Fn);
    }

    private static List<(int Index, string Label)> ClassificationSlots(JsonElement header)
    {
        var slots = new List<(int Index, string Label)>();
        foreach (JsonProperty prop in header.EnumerateObject())
        {
            Match m = DimNameRe.Match(prop.Name);
            if (!m.Success)
            {
                continue;
            }

            // An index over the range is the largest one, which no row has.
            int index = int.TryParse(m.Groups[1].Value, System.Globalization.CultureInfo.InvariantCulture, out int n) ? n : int.MaxValue;
            if (index < 4)
            {
                continue;
            }

            if (prop.Value.ValueKind != JsonValueKind.String)
            {
                throw Item.Mismatch(Fn);
            }

            slots.Add((index, prop.Value.GetString()!));
        }

        slots.Sort((a, b) => a.Index.CompareTo(b.Index));
        return slots;
    }

    private static List<SidraValue> ParseBody(JsonElement? body)
    {
        var array = Item.ArrayOf(Fn, body).ToList();
        if (array.Count == 0)
        {
            throw Item.Mismatch(Fn);
        }

        JsonElement header = array[0];
        if (header.ValueKind != JsonValueKind.Object
            || !header.TryGetProperty("NC", out JsonElement hnc) || hnc.ValueKind != JsonValueKind.String || hnc.GetString() != HeaderNc
            || !header.TryGetProperty("V", out JsonElement hv) || hv.ValueKind != JsonValueKind.String || hv.GetString() != HeaderV)
        {
            throw Item.Mismatch(Fn);
        }

        List<(int Index, string Label)> slots = ClassificationSlots(header);
        var result = new List<SidraValue>(array.Count - 1);
        for (int i = 1; i < array.Count; i++)
        {
            JsonElement row = array[i];
            if (row.ValueKind != JsonValueKind.Object)
            {
                throw Item.Mismatch(Fn);
            }

            string rawV = ReqStr(row, "V");
            string? value;
            string? status;
            string? rangeCode;
            if (SpecialMarks.TryGetValue(rawV, out string? mark))
            {
                value = null;
                status = mark;
                rangeCode = null;
            }
            else if (RangeCodeRe.IsMatch(rawV))
            {
                value = null;
                status = "range";
                rangeCode = rawV;
            }
            else if (DecimalRe.IsMatch(rawV))
            {
                value = rawV;
                status = null;
                rangeCode = null;
            }
            else
            {
                throw Item.Mismatch(Fn);
            }

            var classifications = new List<SidraCategory>(slots.Count);
            foreach ((int index, string label) in slots)
            {
                classifications.Add(new SidraCategory(label, ReqStr(row, $"D{index}C"), ReqStr(row, $"D{index}N")));
            }

            result.Add(new SidraValue(
                ReqStr(row, "NC"),
                ReqStr(row, "NN"),
                ReqStr(row, "D1C"),
                ReqStr(row, "D1N"),
                ReqStr(row, "D2C"),
                ReqStr(row, "D2N"),
                ReqStr(row, "D3C"),
                ReqStr(row, "D3N"),
                OptStr(row, "MC"),
                OptStr(row, "MN"),
                classifications,
                value,
                status,
                rangeCode));
        }

        return result;
    }
}
