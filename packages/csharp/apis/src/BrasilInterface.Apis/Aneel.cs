using System.Globalization;
using System.Net.Http;
using System.Text;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>One activated electricity tariff flag record (aneel.R3).</summary>
public sealed record TariffFlag(
    long Id,
    string GeneratedDate,
    string CompetenceDate,
    string FlagName,
    string AdditionalValue);

/// <summary>One page of tariff flags (aneel.R3).</summary>
public sealed record TariffFlagPage(
    IReadOnlyList<TariffFlag> Items,
    bool HasMore);

/// <summary>Search input record for <see cref="Aneel.SearchDatasetsAsync(AneelDatasetSearchQuery?)"/> (aneel.R4).</summary>
public sealed record AneelDatasetSearchQuery
{
    /// <summary>Search text (trimmed, 1..256 code points before trim).</summary>
    public required string Query { get; init; }

    /// <summary>Optional 1-based page number (null defaults to 1).</summary>
    public long? Page { get; init; }
}

/// <summary>One public ANEEL dataset summary (aneel.R6).</summary>
public sealed record AneelDatasetSummary(
    string Id,
    string Name,
    string Title,
    string? Notes,
    string? Organization,
    long ResourceCount,
    string? ModifiedAt,
    string? LicenseTitle);

/// <summary>One page of dataset summaries (aneel.R6).</summary>
public sealed record AneelDatasetPage(
    IReadOnlyList<AneelDatasetSummary> Items,
    bool HasMore);

/// <summary>ANEEL Dados Abertos CKAN v3 client (aneel.R1 to R9).</summary>
public static class Aneel
{
    private const string FlagsFn = "aneel.listTariffFlags";
    private const string DatasetsFn = "aneel.searchDatasets";
    private const string DefaultRoot = "https://dadosabertos.aneel.gov.br";
    private const string ResourceId = "0591b8f6-fe54-437b-b72b-1aa2efd46e42";
    private const int FlagPageSize = 50;
    private const int DatasetPageSize = 20;
    private const long MaxPage = 1_000_000;

    /// <summary>Lists one page of ANEEL activated electricity tariff flags with default options.</summary>
    public static Task<TariffFlagPage> ListTariffFlagsAsync(long page) =>
        ListTariffFlagsAsync(page, null);

    /// <summary>Lists one page of ANEEL activated electricity tariff flags.</summary>
    public static Task<TariffFlagPage> ListTariffFlagsAsync(long page, ClientOptions? options) =>
        ListTariffFlagsAsync(page, options, Http.Shared);

    /// <summary>Lists one page of ANEEL activated electricity tariff flags until cancelled.</summary>
    public static Task<TariffFlagPage> ListTariffFlagsAsync(long page, CancellationToken cancellationToken = default) =>
        ListTariffFlagsAsync(page, null, cancellationToken);

    /// <summary>Lists one page of ANEEL activated electricity tariff flags until cancelled.</summary>
    public static Task<TariffFlagPage> ListTariffFlagsAsync(long page, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListTariffFlagsAsync(page, options, Http.Shared, cancellationToken);

    internal static async Task<TariffFlagPage> ListTariffFlagsAsync(
        long page,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FlagsFn, DefaultRoot, options);
        CheckPage(FlagsFn, page);
        long offset = (page - 1) * FlagPageSize;
        string path = $"/api/3/action/datastore_search?resource_id={ResourceId}&limit={FlagPageSize}&offset={offset}";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "aneel.R7").ConfigureAwait(false);
        Item result = EnvelopeOf(FlagsFn, body);
        long total = WholeOf(FlagsFn, result, "total");
        var items = result.Items("records").Select(FlagOf).ToList();
        return new TariffFlagPage(items, offset + items.Count < total);
    }

    /// <summary>Searches public ANEEL datasets by text with default options.</summary>
    public static Task<AneelDatasetPage> SearchDatasetsAsync(AneelDatasetSearchQuery? query) =>
        SearchDatasetsAsync(query, null);

    /// <summary>Searches public ANEEL datasets by text.</summary>
    public static Task<AneelDatasetPage> SearchDatasetsAsync(AneelDatasetSearchQuery? query, ClientOptions? options) =>
        SearchDatasetsAsync(query, options, Http.Shared);

    /// <summary>Searches public ANEEL datasets by text until cancelled.</summary>
    public static Task<AneelDatasetPage> SearchDatasetsAsync(AneelDatasetSearchQuery? query, CancellationToken cancellationToken = default) =>
        SearchDatasetsAsync(query, null, cancellationToken);

    /// <summary>Searches public ANEEL datasets by text until cancelled.</summary>
    public static Task<AneelDatasetPage> SearchDatasetsAsync(AneelDatasetSearchQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        SearchDatasetsAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<AneelDatasetPage> SearchDatasetsAsync(
        AneelDatasetSearchQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(DatasetsFn, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(DatasetsFn, "query", "aneel.R4", "query must be an object");
        }

        string text = QueryTextOf(query.Query);
        long page = query.Page ?? 1;
        CheckPage(DatasetsFn, page);
        long start = (page - 1) * DatasetPageSize;
        string path = $"/api/3/action/package_search?q={EncodeValue(text)}&rows={DatasetPageSize}&start={start}";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "aneel.R7").ConfigureAwait(false);
        Item result = EnvelopeOf(DatasetsFn, body);
        long count = WholeOf(DatasetsFn, result, "count");
        var items = result.Items("results").Select(DatasetOf).ToList();
        return new AneelDatasetPage(items, start + items.Count < count);
    }

    private static void CheckPage(string fn, long page)
    {
        if (page is < 1 or > MaxPage)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "page", "aneel.R1", "page must be an integer from 1 to 1000000");
        }
    }

    private static string QueryTextOf(string? value)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(DatasetsFn, "query", "aneel.R4", "query is over 256 code points");
        }

        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadInput(DatasetsFn, "query", "aneel.R4", "query is not valid text");
        }

        string text = Text.Trimmed(value);
        if (text.Length == 0)
        {
            throw BrasilInterfaceApiException.BadArgument(DatasetsFn, "query", "aneel.R4", "query is empty");
        }

        return text;
    }

    private static string EncodeValue(string text)
    {
        var outText = new StringBuilder();
        foreach (byte b in Encoding.UTF8.GetBytes(text))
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

    private static Item EnvelopeOf(string fn, JsonElement? body)
    {
        if (body is not { ValueKind: JsonValueKind.Object } root)
        {
            throw Item.Mismatch(fn);
        }

        if (!root.TryGetProperty("success", out JsonElement success) || success.ValueKind != JsonValueKind.True)
        {
            throw Item.Mismatch(fn);
        }

        if (!root.TryGetProperty("result", out JsonElement result) || result.ValueKind != JsonValueKind.Object)
        {
            throw Item.Mismatch(fn);
        }

        return new Item(fn, result);
    }

    private static long WholeOf(string fn, Item row, string key) =>
        row.OptCount(key) ?? throw Item.Mismatch(fn);

    private static string ReadIsoDate(string fn, Item row, string key)
    {
        string value = row.Text(key);
        if (IsoDate.ParseDay(value) is null)
        {
            throw Item.Mismatch(fn);
        }

        return value;
    }

    private static TariffFlag FlagOf(Item row) => new(
        WholeOf(FlagsFn, row, "_id"),
        ReadIsoDate(FlagsFn, row, "DatGeracaoConjuntoDados"),
        ReadIsoDate(FlagsFn, row, "DatCompetencia"),
        row.Text("NomBandeiraAcionada"),
        row.Text("VlrAdicionalBandeira"));

    private static AneelDatasetSummary DatasetOf(Item row)
    {
        Item? org = row.OptObj("organization");
        string? orgTitle = org?.OptText("title");

        return new AneelDatasetSummary(
            row.Text("id"),
            row.Text("name"),
            row.Text("title"),
            row.OptText("notes"),
            orgTitle,
            WholeOf(DatasetsFn, row, "num_resources"),
            row.OptText("metadata_modified"),
            row.OptText("license_title"));
    }
}
