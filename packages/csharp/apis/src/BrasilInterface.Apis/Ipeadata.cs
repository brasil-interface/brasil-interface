using System.Globalization;
using System.Net.Http;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>Metadata record of one IPEADATA series (ipeadata.R3).</summary>
public sealed record SeriesMetadata(
    string Code,
    string? Name,
    string? Comment,
    string? UpdatedAt,
    string? Base,
    string? SourceAcronym,
    string? SourceName,
    string? SourceUrl,
    string? Frequency,
    string? Unit,
    string? Multiplier,
    string? Status,
    long ThemeCode,
    string? CountryCode,
    bool? Numeric);

/// <summary>One observation of an IPEADATA time series (ipeadata.R4).</summary>
public sealed record SeriesValue(
    string Code,
    string Date,
    string? Value,
    string TerritoryLevel,
    string TerritoryCode);

/// <summary>IPEADATA OData v4 client: series metadata and observations (ipeadata.R1 to R8).</summary>
public static class Ipeadata
{
    private const string DefaultRoot = "https://www.ipeadata.gov.br";
    private const string ApiPrefix = "/api/odata4";
    private const int MaxExp = 324;
    private static readonly Regex IntPattern = new(@"\A-?[0-9]+\z", RegexOptions.CultureInvariant);
    private static readonly Regex DecimalToken = new(@"\A(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?\z", RegexOptions.CultureInvariant);
    private static readonly Regex DatePrefix = new(@"\A([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\z|T)", RegexOptions.CultureInvariant);

    /// <summary>Metadata of one series by code, or null when not found (ipeadata.R3, R5).</summary>
    public static Task<SeriesMetadata?> GetMetadataAsync(string? seriesCode) =>
        GetMetadataAsync(seriesCode, null);

    /// <summary>Metadata of one series by code, or null when not found.</summary>
    public static Task<SeriesMetadata?> GetMetadataAsync(string? seriesCode, ClientOptions? options) =>
        GetMetadataAsync(seriesCode, options, Http.Shared);

    /// <summary>Metadata of one series by code, until cancelled.</summary>
    public static Task<SeriesMetadata?> GetMetadataAsync(string? seriesCode, CancellationToken cancellationToken = default) =>
        GetMetadataAsync(seriesCode, null, cancellationToken);

    /// <summary>Metadata of one series by code, until cancelled.</summary>
    public static Task<SeriesMetadata?> GetMetadataAsync(string? seriesCode, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetMetadataAsync(seriesCode, options, Http.Shared, cancellationToken);

    /// <summary>Every observation of one series by code, in service order (ipeadata.R4, R5).</summary>
    public static Task<IReadOnlyList<SeriesValue>> GetValuesAsync(string? seriesCode) =>
        GetValuesAsync(seriesCode, null);

    /// <summary>Every observation of one series by code, in service order.</summary>
    public static Task<IReadOnlyList<SeriesValue>> GetValuesAsync(string? seriesCode, ClientOptions? options) =>
        GetValuesAsync(seriesCode, options, Http.Shared);

    /// <summary>Every observation of one series by code, until cancelled.</summary>
    public static Task<IReadOnlyList<SeriesValue>> GetValuesAsync(string? seriesCode, CancellationToken cancellationToken = default) =>
        GetValuesAsync(seriesCode, null, cancellationToken);

    /// <summary>Every observation of one series by code, until cancelled.</summary>
    public static Task<IReadOnlyList<SeriesValue>> GetValuesAsync(string? seriesCode, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetValuesAsync(seriesCode, options, Http.Shared, cancellationToken);

    internal static async Task<SeriesMetadata?> GetMetadataAsync(
        string? seriesCode,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        const string fn = "ipeadata.getMetadata";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        string code = EncodeLiteral(SeriesCodeOf(fn, seriesCode));
        string path = $"{ApiPrefix}/Metadados('{code}')";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "ipeadata.R6").ConfigureAwait(false);
        var rows = ValueList(fn, body);
        if (rows.Count == 0)
        {
            return null;
        }

        if (rows.Count != 1)
        {
            throw Item.Mismatch(fn);
        }

        return MetadataOf(fn, rows[0]);
    }

    internal static async Task<IReadOnlyList<SeriesValue>> GetValuesAsync(
        string? seriesCode,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        const string fn = "ipeadata.getValues";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        string code = EncodeLiteral(SeriesCodeOf(fn, seriesCode));
        string path = $"{ApiPrefix}/ValoresSerie(SERCODIGO='{code}')";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "ipeadata.R6").ConfigureAwait(false);
        return ValueList(fn, body).Select(el => ValueOf(fn, el)).ToList();
    }

    private static List<JsonElement> ValueList(string fn, JsonElement? body)
    {
        if (body is not { ValueKind: JsonValueKind.Object } obj || !obj.TryGetProperty("value", out JsonElement list))
        {
            throw Item.Mismatch(fn);
        }

        return Item.ArrayOf(fn, list).ToList();
    }

    private static string SeriesCodeOf(string fn, string? value)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "seriesCode", "ipeadata.R1", "seriesCode is over 256 code points");
        }

        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadInput(fn, "seriesCode", "ipeadata.R1", "seriesCode is not valid text");
        }

        string text = Text.Trimmed(value);
        if (text.Length == 0)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "seriesCode", "ipeadata.R1", "seriesCode is empty");
        }

        return text;
    }

    private static string EncodeLiteral(string text)
    {
        var outText = new StringBuilder();
        foreach (byte b in Encoding.UTF8.GetBytes(text.Replace("'", "''", StringComparison.Ordinal)))
        {
            if (b < 0x80 && (char.IsAsciiLetterOrDigit((char)b) || b is (byte)'-' or (byte)'.' or (byte)'_' or (byte)'~'))
            {
                outText.Append((char)b);
            }
            else
            {
                outText.Append('%').Append(b.ToString("X2", CultureInfo.InvariantCulture));
            }
        }

        return outText.ToString();
    }

    private static JsonElement RequiredProperty(string fn, JsonElement obj, string name) =>
        obj.TryGetProperty(name, out JsonElement value) ? value : throw Item.Mismatch(fn);

    private static bool? OptBool(string fn, JsonElement obj, string name)
    {
        JsonElement value = RequiredProperty(fn, obj, name);
        return value.ValueKind switch
        {
            JsonValueKind.Null => null,
            JsonValueKind.True => true,
            JsonValueKind.False => false,
            _ => throw Item.Mismatch(fn),
        };
    }

    private static long ReqInt32(string fn, Item item, string name)
    {
        string text = item.DecimalText(name);
        if (!IntPattern.IsMatch(text) || !long.TryParse(text, CultureInfo.InvariantCulture, out long n) || n is < int.MinValue or > int.MaxValue)
        {
            throw Item.Mismatch(fn);
        }

        return n;
    }

    private static string IsoDatePrefix(string fn, Item item, string name)
    {
        string raw = item.Text(name);
        Match m = DatePrefix.Match(raw);
        if (!m.Success)
        {
            throw Item.Mismatch(fn);
        }

        string day = m.Groups[1].Value;
        return IsoDate.ParseDay(day) is null ? throw Item.Mismatch(fn) : day;
    }

    private static string? PlainDecimal(string fn, JsonElement obj, string name)
    {
        JsonElement value = RequiredProperty(fn, obj, name);
        if (value.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        if (value.ValueKind != JsonValueKind.Number)
        {
            throw Item.Mismatch(fn);
        }

        Match m = DecimalToken.Match(value.GetRawText());
        if (!m.Success)
        {
            throw Item.Mismatch(fn);
        }

        string sign = m.Groups[1].Value;
        string intPart = m.Groups[2].Value;
        string fracPart = m.Groups[3].Success ? m.Groups[3].Value : string.Empty;
        int exp = 0;
        if (m.Groups[4].Success)
        {
            if (!int.TryParse(m.Groups[4].Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out exp) || exp is < -MaxExp or > MaxExp)
            {
                throw Item.Mismatch(fn);
            }
        }

        string digits = intPart + fracPart;
        int point = intPart.Length + exp;
        string expanded;
        if (point <= 0)
        {
            expanded = "0." + new string('0', -point) + digits;
        }
        else if (point >= digits.Length)
        {
            expanded = digits + new string('0', point - digits.Length);
        }
        else
        {
            expanded = digits[..point] + "." + digits[point..];
        }

        int dot = expanded.IndexOf('.', StringComparison.Ordinal);
        string result;
        if (dot >= 0)
        {
            string head = expanded[..dot].TrimStart('0');
            if (head.Length == 0)
            {
                head = "0";
            }

            string tail = expanded[(dot + 1)..].TrimEnd('0');
            result = tail.Length == 0 ? head : $"{head}.{tail}";
        }
        else
        {
            result = expanded.TrimStart('0');
            if (result.Length == 0)
            {
                result = "0";
            }
        }

        return result == "0" ? "0" : sign + result;
    }

    private static SeriesMetadata MetadataOf(string fn, JsonElement raw)
    {
        var item = new Item(fn, raw);
        return new SeriesMetadata(
            item.Text("SERCODIGO"),
            item.OptText("SERNOME"),
            item.OptText("SERCOMENTARIO"),
            item.OptText("SERATUALIZACAO"),
            item.OptText("BASNOME"),
            item.OptText("FNTSIGLA"),
            item.OptText("FNTNOME"),
            item.OptText("FNTURL"),
            item.OptText("PERNOME"),
            item.OptText("UNINOME"),
            item.OptText("MULNOME"),
            item.OptText("SERSTATUS"),
            ReqInt32(fn, item, "TEMCODIGO"),
            item.OptText("PAICODIGO"),
            OptBool(fn, raw, "SERNUMERICA"));
    }

    private static SeriesValue ValueOf(string fn, JsonElement raw)
    {
        var item = new Item(fn, raw);
        return new SeriesValue(
            item.Text("SERCODIGO"),
            IsoDatePrefix(fn, item, "VALDATA"),
            PlainDecimal(fn, raw, "VALVALOR"),
            item.Text("NIVNOME"),
            item.Text("TERCODIGO"));
    }
}
