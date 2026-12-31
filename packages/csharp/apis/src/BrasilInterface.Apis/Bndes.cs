using System.Globalization;
using System.Net.Http;
using System.Text;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>Search parameters for BNDES CKAN datasets (bndes.R1).</summary>
public sealed record BndesDatasetSearchQuery(string Query, long? Page = null);

/// <summary>One dataset summary returned by <see cref="Bndes.SearchDatasetsAsync(BndesDatasetSearchQuery)"/> (bndes.R4).</summary>
public sealed record BndesDatasetSummary(
    string Id,
    string Name,
    string Title,
    string? Notes,
    string? Link,
    string? Organization,
    string? ModifiedAt,
    long ResourceCount);

/// <summary>One page of dataset search results (bndes.R4).</summary>
public sealed record BndesDatasetPage(IReadOnlyList<BndesDatasetSummary> Items, bool HasMore);

/// <summary>One resource inside a <see cref="BndesDataset"/> (bndes.R5).</summary>
public sealed record BndesDatasetResource(
    string Id,
    string Name,
    string Format,
    string? ResourceLink,
    string? Description,
    long? Size,
    string? LastModified);

/// <summary>Full dataset metadata returned by <see cref="Bndes.GetDatasetAsync(string?)"/> (bndes.R5).</summary>
public sealed record BndesDataset(
    string Id,
    string Name,
    string Title,
    string? Notes,
    string? Link,
    string? Organization,
    string? LicenseTitle,
    string? ModifiedAt,
    IReadOnlyList<string> Tags,
    IReadOnlyList<BndesDatasetResource> Resources);

/// <summary>BNDES Dados Abertos CKAN v3 catalog client (bndes.R1 to R8).</summary>
public static class Bndes
{
    private const string FnSearch = "bndes.searchDatasets";
    private const string FnGet = "bndes.getDataset";
    private const string DefaultRoot = "https://dadosabertos.bndes.gov.br";
    private const long PageSize = 20L;
    private const long MaxWhole = (1L << 53) - 1L;
    private const long MaxPage = MaxWhole / PageSize;

    /// <summary>Search public datasets in the BNDES CKAN v3 catalog with default options.</summary>
    public static Task<BndesDatasetPage> SearchDatasetsAsync(BndesDatasetSearchQuery? query) =>
        SearchDatasetsAsync(query, null);

    /// <summary>Search public datasets in the BNDES CKAN v3 catalog (20 per page).</summary>
    public static Task<BndesDatasetPage> SearchDatasetsAsync(BndesDatasetSearchQuery? query, ClientOptions? options) =>
        SearchDatasetsAsync(query, options, Http.Shared);

    /// <summary>Search public datasets with default options, until cancelled.</summary>
    public static Task<BndesDatasetPage> SearchDatasetsAsync(BndesDatasetSearchQuery? query, CancellationToken cancellationToken = default) =>
        SearchDatasetsAsync(query, null, cancellationToken);

    /// <summary>Search public datasets until cancelled.</summary>
    public static Task<BndesDatasetPage> SearchDatasetsAsync(BndesDatasetSearchQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        SearchDatasetsAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<BndesDatasetPage> SearchDatasetsAsync(
        BndesDatasetSearchQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnSearch, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(FnSearch, "query", "bndes.R1", "query is null");
        }

        string text = CleanText(FnSearch, "query", "bndes.R1", query.Query, asInput: false);
        long page = query.Page ?? 1L;
        if (page < 1L || page > MaxPage)
        {
            throw BrasilInterfaceApiException.BadArgument(FnSearch, "page", "bndes.R1", "page is out of range");
        }

        long start = (page - 1L) * PageSize;
        string path = $"/api/3/action/package_search?q={EncodeValue(text)}&rows={PageSize}&start={start}";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "C-ERR-2").ConfigureAwait(false);
        Item result = EnvelopeResult(FnSearch, body);
        long count = WholeOf(FnSearch, result, "count");
        List<BndesDatasetSummary> items = result.Items("results").Select(SummaryOf).ToList();
        return new BndesDatasetPage(items, start + items.Count < count);
    }

    /// <summary>Fetch metadata and resources for a BNDES dataset with default options (null on 404).</summary>
    public static Task<BndesDataset?> GetDatasetAsync(string? name) =>
        GetDatasetAsync(name, null);

    /// <summary>Fetch metadata and resources for a BNDES dataset (null on 404).</summary>
    public static Task<BndesDataset?> GetDatasetAsync(string? name, ClientOptions? options) =>
        GetDatasetAsync(name, options, Http.Shared);

    /// <summary>Fetch metadata and resources with default options, until cancelled.</summary>
    public static Task<BndesDataset?> GetDatasetAsync(string? name, CancellationToken cancellationToken = default) =>
        GetDatasetAsync(name, null, cancellationToken);

    /// <summary>Fetch metadata and resources until cancelled.</summary>
    public static Task<BndesDataset?> GetDatasetAsync(string? name, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetDatasetAsync(name, options, Http.Shared, cancellationToken);

    internal static async Task<BndesDataset?> GetDatasetAsync(
        string? name,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnGet, DefaultRoot, options);
        string text = CleanText(FnGet, "name", "bndes.R2", name, asInput: true);
        string path = $"/api/3/action/package_show?id={EncodeValue(text)}";
        Reply reply = await Http.GetAsync(http, client, path, cancellationToken).ConfigureAwait(false);
        if (reply.Status == 404)
        {
            return null;
        }

        Item result = EnvelopeResult(FnGet, Http.JsonOf(reply.Text));
        List<string> tags = result.Items("tags").Select(t => t.Text("name")).ToList();
        List<BndesDatasetResource> resources = result.Items("resources").Select(ResourceOf).ToList();
        return new BndesDataset(
            result.Text("id"),
            result.Text("name"),
            result.Text("title"),
            result.OptText("notes"),
            OptLink(result, "url"),
            OrgTitle(result),
            result.OptText("license_title"),
            result.OptText("metadata_modified"),
            tags,
            resources);
    }

    private static string CleanText(string fn, string field, string rule, string? value, bool asInput)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} is over 256 code points");
        }

        if (value is null || !Text.WellFormed(value))
        {
            throw asInput
                ? BrasilInterfaceApiException.BadInput(fn, field, rule, $"{field} is not valid text")
                : BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} is not valid text");
        }

        string text = Text.Trimmed(value);
        if (text.Length == 0)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} is empty");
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

    private static Item EnvelopeResult(string fn, JsonElement? body)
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

    private static string? OptLink(Item item, string key) =>
        item.OptText(key) is { Length: > 0 } link ? link : null;

    private static string? OrgTitle(Item item) =>
        item.OptObj("organization")?.Text("title");

    private static long WholeOf(string fn, Item item, string key) =>
        item.OptCount(key) ?? throw Item.Mismatch(fn);

    private static BndesDatasetSummary SummaryOf(Item item) => new(
        item.Text("id"),
        item.Text("name"),
        item.Text("title"),
        item.OptText("notes"),
        OptLink(item, "url"),
        OrgTitle(item),
        item.OptText("metadata_modified"),
        WholeOf(FnSearch, item, "num_resources"));

    private static BndesDatasetResource ResourceOf(Item item) => new(
        item.Text("id"),
        item.Text("name"),
        item.Text("format"),
        OptLink(item, "url"),
        item.OptText("description"),
        item.OptCount("size"),
        item.OptText("last_modified"));
}
