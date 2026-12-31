using System.Globalization;
using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>Query parameters for <see cref="Pncp.ListTendersAsync(TenderQuery?, ClientOptions?)"/> (pncp.R2).</summary>
public sealed record TenderQuery(
    string? StartDate,
    string? EndDate,
    long Modality,
    long? Page = null);

/// <summary>Public procurement notice summary returned by PNCP (pncp.R4).</summary>
public sealed record Tender(
    string ControlNumber,
    string PurchaseNumber,
    long Year,
    string? Process,
    string OrganCnpj,
    string OrganName,
    string UnitName,
    string Municipality,
    string Uf,
    long ModalityId,
    string ModalityName,
    string Status,
    string Description,
    string? EstimatedTotal,
    string PublishedAt);

/// <summary>One page of <see cref="Tender"/> notices (pncp.R4).</summary>
public sealed record TenderPage(IReadOnlyList<Tender> Items, bool HasMore);

/// <summary>Public government organ metadata returned by PNCP (pncp.R6).</summary>
public sealed record Organ(
    string Cnpj,
    string LegalName,
    string? TradeName,
    string? LegalNatureCode,
    string? LegalNature,
    string? Sphere,
    string? Power,
    string? Status,
    bool Active,
    bool Validated);

/// <summary>PNCP (Portal Nacional de Contratações Públicas) public API client (pncp.R1 to R9).</summary>
public static class Pncp
{
    private const string ListFn = "pncp.listTenders";
    private const string OrganFn = "pncp.getOrgan";
    private const string DefaultRoot = "https://pncp.gov.br";
    private const int PageSize = 10;
    private const long ModalityMax = 9999;
    private const long WholeMax = 9_007_199_254_740_991;

    private static readonly Regex IsoDayRegex = new(@"\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z", RegexOptions.CultureInvariant);
    private static readonly Regex WholeRegex = new(@"\A[0-9]+\z", RegexOptions.CultureInvariant);
    private static readonly Regex CnpjSepRegex = new(@"[./\- ]", RegexOptions.CultureInvariant);
    private static readonly Regex CnpjDigitRegex = new(@"\A[0-9A-Za-z]{12}[0-9]{2}\z", RegexOptions.CultureInvariant);

    /// <summary>Lists one page of public procurement notices published on PNCP, with default options.</summary>
    public static Task<TenderPage> ListTendersAsync(TenderQuery? query) =>
        ListTendersAsync(query, null);

    /// <summary>Lists one page of public procurement notices published on PNCP.</summary>
    public static Task<TenderPage> ListTendersAsync(TenderQuery? query, ClientOptions? options) =>
        ListTendersAsync(query, options, Http.Shared);

    /// <summary>Lists one page of public procurement notices published on PNCP, with cancellation.</summary>
    public static Task<TenderPage> ListTendersAsync(TenderQuery? query, CancellationToken cancellationToken = default) =>
        ListTendersAsync(query, null, cancellationToken);

    /// <summary>Lists one page of public procurement notices published on PNCP, with options and cancellation.</summary>
    public static Task<TenderPage> ListTendersAsync(TenderQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListTendersAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<TenderPage> ListTendersAsync(
        TenderQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(ListFn, DefaultRoot, options);
        (string start, string end, long modality, long page) = ParseQuery(query);
        string path =
            $"/api/consulta/v1/contratacoes/publicacao?dataInicial={start}&dataFinal={end}"
            + $"&codigoModalidadeContratacao={modality}&pagina={page}&tamanhoPagina={PageSize}";
        Reply reply = await Http.GetAsync(http, client, path, cancellationToken).ConfigureAwait(false);
        if (reply.Status == 404)
        {
            throw new BrasilInterfaceApiException(ApiErrorKind.NotFound, ListFn, "pncp.R7", $"{ListFn}: HTTP 404");
        }

        if (reply.Status == 204)
        {
            return new TenderPage([], false);
        }

        JsonElement body = ParseBody(ListFn, reply.Text);
        if (body.ValueKind != JsonValueKind.Object
            || !body.TryGetProperty("data", out JsonElement data)
            || data.ValueKind != JsonValueKind.Array)
        {
            throw Item.Mismatch(ListFn);
        }

        bool hasMore = HasMoreOf(body);
        var items = new List<Tender>(data.GetArrayLength());
        foreach (JsonElement row in data.EnumerateArray())
        {
            items.Add(TenderOf(row));
        }

        return new TenderPage(items, hasMore);
    }

    /// <summary>Looks up public metadata for a government organ by CNPJ, with default options.</summary>
    public static Task<Organ?> GetOrganAsync(string? cnpj) =>
        GetOrganAsync(cnpj, null);

    /// <summary>Looks up public metadata for a government organ by CNPJ, or null on HTTP 404.</summary>
    public static Task<Organ?> GetOrganAsync(string? cnpj, ClientOptions? options) =>
        GetOrganAsync(cnpj, options, Http.Shared);

    /// <summary>Looks up public metadata for a government organ by CNPJ, with cancellation.</summary>
    public static Task<Organ?> GetOrganAsync(string? cnpj, CancellationToken cancellationToken = default) =>
        GetOrganAsync(cnpj, null, cancellationToken);

    /// <summary>Looks up public metadata for a government organ by CNPJ, with options and cancellation.</summary>
    public static Task<Organ?> GetOrganAsync(string? cnpj, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetOrganAsync(cnpj, options, Http.Shared, cancellationToken);

    internal static async Task<Organ?> GetOrganAsync(
        string? cnpj,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(OrganFn, DefaultRoot, options);
        string digits = CnpjOf(cnpj);
        Reply reply = await Http.GetAsync(
            http,
            client,
            $"/api/pncp/v1/orgaos/{digits}",
            cancellationToken,
            new Refusal("cnpj", "pncp.R5")).ConfigureAwait(false);
        if (reply.Status == 404)
        {
            return null;
        }

        JsonElement body = ParseBody(OrganFn, reply.Text);
        if (body.ValueKind != JsonValueKind.Object)
        {
            throw Item.Mismatch(OrganFn);
        }

        var item = new Item(OrganFn, body);
        return new Organ(
            item.Text("cnpj"),
            item.Text("razaoSocial"),
            OptStr(body, item, "nomeFantasia"),
            OptStr(body, item, "codigoNaturezaJuridica"),
            OptStr(body, item, "descricaoNaturezaJuridica"),
            OptStr(body, item, "esferaId"),
            OptStr(body, item, "poderId"),
            OptStr(body, item, "situacaoCadastral"),
            BoolOf(OrganFn, body, "statusAtivo"),
            BoolOf(OrganFn, body, "validado"));
    }

    private static (string Start, string End, long Modality, long Page) ParseQuery(TenderQuery? query)
    {
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(ListFn, "query", "pncp.R2", "query must be an object");
        }

        int startDay = ParseDate("startDate", query.StartDate);
        int endDay = ParseDate("endDate", query.EndDate);
        if (query.Modality is < 1 or > ModalityMax)
        {
            throw BrasilInterfaceApiException.BadArgument(ListFn, "modality", "pncp.R2", "modality must be in [1, 9999]");
        }

        long page = query.Page ?? 1;
        if (page is < 1 or > WholeMax)
        {
            throw BrasilInterfaceApiException.BadArgument(ListFn, "page", "pncp.R2", "page must be in [1, 2^53 - 1]");
        }

        if (startDay > endDay)
        {
            throw BrasilInterfaceApiException.BadArgument(ListFn, "endDate", "pncp.R2", "endDate must be on or after startDate");
        }

        return (
            DateOnly.FromDayNumber(startDay).ToString("yyyyMMdd", CultureInfo.InvariantCulture),
            DateOnly.FromDayNumber(endDay).ToString("yyyyMMdd", CultureInfo.InvariantCulture),
            query.Modality,
            page);
    }

    private static int ParseDate(string field, string? value)
    {
        if (value is null)
        {
            throw BrasilInterfaceApiException.BadArgument(ListFn, field, "pncp.R2", $"{field} must be a string");
        }

        if (!IsoDayRegex.IsMatch(value))
        {
            throw BrasilInterfaceApiException.BadInput(ListFn, field, "pncp.R2", $"{field} is not an ISO date");
        }

        return IsoDate.ParseDay(value)
            ?? throw BrasilInterfaceApiException.BadInput(ListFn, field, "pncp.R2", $"{field} is not an ISO date");
    }

    private static string CnpjOf(string? value)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(OrganFn, "cnpj", "pncp.R5", "cnpj is over 256 code points");
        }

        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadInput(OrganFn, "cnpj", "pncp.R5", "cnpj is not valid text");
        }

        string digits = CnpjSepRegex.Replace(Text.Trimmed(value), "");
        if (!CnpjDigitRegex.IsMatch(digits))
        {
            throw BrasilInterfaceApiException.BadArgument(OrganFn, "cnpj", "pncp.R5", "cnpj must be 12 alphanumeric characters and 2 digits");
        }

        return digits.ToUpperInvariant();
    }

    private static JsonElement ParseBody(string fn, string text)
    {
        try
        {
            using var doc = JsonDocument.Parse(text);
            return doc.RootElement.Clone();
        }
        catch (JsonException)
        {
            throw Item.Mismatch(fn);
        }
    }

    private static Tender TenderOf(JsonElement row)
    {
        if (row.ValueKind != JsonValueKind.Object)
        {
            throw Item.Mismatch(ListFn);
        }

        var item = new Item(ListFn, row);
        Item organ = item.Obj("orgaoEntidade");
        Item unit = item.Obj("unidadeOrgao");
        string? estimated = !row.TryGetProperty("valorTotalEstimado", out JsonElement est)
            || est.ValueKind == JsonValueKind.Null
            ? null
            : item.DecimalText("valorTotalEstimado");
        return new Tender(
            item.Text("numeroControlePNCP"),
            item.Text("numeroCompra"),
            WholeOf(row, "anoCompra"),
            OptStr(row, item, "processo"),
            organ.Text("cnpj"),
            organ.Text("razaoSocial"),
            unit.Text("nomeUnidade"),
            unit.Text("municipioNome"),
            unit.Text("ufSigla"),
            WholeOf(row, "modalidadeId"),
            item.Text("modalidadeNome"),
            item.Text("situacaoCompraNome"),
            item.Text("objetoCompra"),
            estimated,
            item.Text("dataPublicacaoPncp"));
    }

    private static bool HasMoreOf(JsonElement body)
    {
        if (body.TryGetProperty("paginasRestantes", out JsonElement rem) && rem.ValueKind != JsonValueKind.Null)
        {
            return WholeElement(rem) > 0;
        }

        if (body.TryGetProperty("numeroPagina", out JsonElement page)
            && body.TryGetProperty("totalPaginas", out JsonElement total))
        {
            return WholeElement(page) < WholeElement(total);
        }

        throw Item.Mismatch(ListFn);
    }

    private static long WholeOf(JsonElement row, string key) =>
        row.TryGetProperty(key, out JsonElement value) ? WholeElement(value) : throw Item.Mismatch(ListFn);

    private static long WholeElement(JsonElement value)
    {
        if (value.ValueKind != JsonValueKind.Number)
        {
            throw Item.Mismatch(ListFn);
        }

        string text = value.GetRawText();
        if (!WholeRegex.IsMatch(text) || !long.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out long parsed) || parsed > WholeMax)
        {
            throw Item.Mismatch(ListFn);
        }

        return parsed;
    }

    private static string? OptStr(JsonElement row, Item item, string key) =>
        !row.TryGetProperty(key, out JsonElement value) || value.ValueKind == JsonValueKind.Null
            ? null
            : item.Text(key);

    private static bool BoolOf(string fn, JsonElement row, string key) =>
        row.TryGetProperty(key, out JsonElement value) && value.ValueKind is JsonValueKind.True or JsonValueKind.False
            ? value.GetBoolean()
            : throw Item.Mismatch(fn);
}
