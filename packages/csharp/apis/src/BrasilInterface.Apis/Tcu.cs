using System.Net.Http;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>One public TCU ruling (acórdão, tcu.R3).</summary>
public sealed record Ruling(
    string Key,
    string Type,
    string Year,
    string Title,
    string Number,
    string? MinutesNumber,
    string Panel,
    string SessionDate,
    string Rapporteur,
    string Status,
    string? Summary,
    string? File,
    string? Pdf,
    string? Link);

/// <summary>One debarred legal entity (CNPJ) sanctioned by TCU (tcu.R7).</summary>
public sealed record DebarredCompany(
    string CaseNumber,
    string Name,
    string? Cnpj,
    string? Municipality,
    string? State,
    string RulingNumber,
    string RulingDate,
    string FinalJudgmentDate,
    string SanctionEndDate,
    string Deliberations,
    string Tracking);

/// <summary>TCU Open Data: public rulings and debarred legal entities (tcu.R1 to R9).</summary>
public static class Tcu
{
    private const string FnRulings = "tcu.listRulings";
    private const string FnDebarred = "tcu.listDebarredCompanies";
    private const string RulingsBase = "https://dados-abertos.apps.tcu.gov.br";
    private const string RulingsPath = "/api/acordao/recupera-acordaos";
    private const string DebarredBase = "https://certidoes.apps.tcu.gov.br";
    private const string DebarredPath = "/api/publico/responsaveis-inidoneos";
    private const long MaxOffset = 9_007_199_254_740_991L;
    private const long MaxLimit = 100L;

    /// <summary>List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9).</summary>
    public static Task<IReadOnlyList<Ruling>> ListRulingsAsync(long offset, long limit) =>
        ListRulingsAsync(offset, limit, null, Http.Shared);

    /// <summary>List public TCU rulings with options.</summary>
    public static Task<IReadOnlyList<Ruling>> ListRulingsAsync(long offset, long limit, ClientOptions? options) =>
        ListRulingsAsync(offset, limit, options, Http.Shared);

    /// <summary>List public TCU rulings with cancellation.</summary>
    public static Task<IReadOnlyList<Ruling>> ListRulingsAsync(long offset, long limit, CancellationToken cancellationToken = default) =>
        ListRulingsAsync(offset, limit, null, Http.Shared, cancellationToken);

    /// <summary>List public TCU rulings with options and cancellation.</summary>
    public static Task<IReadOnlyList<Ruling>> ListRulingsAsync(long offset, long limit, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListRulingsAsync(offset, limit, options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<Ruling>> ListRulingsAsync(
        long offset,
        long limit,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnRulings, RulingsBase, options);
        if (offset is < 0 or > MaxOffset)
        {
            throw BrasilInterfaceApiException.BadArgument(FnRulings, "offset", "tcu.R1", "offset out of range");
        }

        if (limit is < 1 or > MaxLimit)
        {
            throw BrasilInterfaceApiException.BadArgument(FnRulings, "limit", "tcu.R2", "limit must be between 1 and 100");
        }

        string path = $"{RulingsPath}?inicio={offset}&quantidade={limit}";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "tcu.R5").ConfigureAwait(false);
        if (body is not { ValueKind: JsonValueKind.Array } array)
        {
            throw Item.Mismatch(FnRulings);
        }

        var result = new List<Ruling>(array.GetArrayLength());
        foreach (JsonElement element in array.EnumerateArray())
        {
            result.Add(RulingOf(new Item(FnRulings, element)));
        }

        return result;
    }

    /// <summary>List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8).</summary>
    public static Task<IReadOnlyList<DebarredCompany>> ListDebarredCompaniesAsync() =>
        ListDebarredCompaniesAsync(null, Http.Shared);

    /// <summary>List debarred legal entities (CNPJ) with options.</summary>
    public static Task<IReadOnlyList<DebarredCompany>> ListDebarredCompaniesAsync(ClientOptions? options) =>
        ListDebarredCompaniesAsync(options, Http.Shared);

    /// <summary>List debarred legal entities (CNPJ) with cancellation.</summary>
    public static Task<IReadOnlyList<DebarredCompany>> ListDebarredCompaniesAsync(CancellationToken cancellationToken = default) =>
        ListDebarredCompaniesAsync(null, Http.Shared, cancellationToken);

    /// <summary>List debarred legal entities (CNPJ) with options and cancellation.</summary>
    public static Task<IReadOnlyList<DebarredCompany>> ListDebarredCompaniesAsync(ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListDebarredCompaniesAsync(options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<DebarredCompany>> ListDebarredCompaniesAsync(
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnDebarred, DebarredBase, options);
        Reply reply = await Http.PostAsync(http, client, DebarredPath, "{}", cancellationToken).ConfigureAwait(false);
        if (reply.Status == 404)
        {
            throw new BrasilInterfaceApiException(ApiErrorKind.NotFound, FnDebarred, "tcu.R8", $"{FnDebarred}: HTTP 404");
        }

        JsonElement? body = Http.JsonOf(reply.Text);
        if (body is not { ValueKind: JsonValueKind.Array } array)
        {
            throw Item.Mismatch(FnDebarred);
        }

        var result = new List<DebarredCompany>();
        foreach (JsonElement element in array.EnumerateArray())
        {
            var row = new Item(FnDebarred, element);
            if (row.Text("tipoRegistro") == "CNPJ")
            {
                result.Add(DebarredOf(row));
            }
        }

        return result;
    }

    private static string BrDate(string fn, Item row, string field)
    {
        string raw = row.Text(field);
        if (raw.Length != 10 || raw[2] != '/' || raw[5] != '/')
        {
            throw Item.Mismatch(fn);
        }

        string iso = $"{raw[6..10]}-{raw[3..5]}-{raw[0..2]}";
        if (IsoDate.ParseDay(iso) is null)
        {
            throw Item.Mismatch(fn);
        }

        return iso;
    }

    private static Ruling RulingOf(Item row) => new(
        row.Text("key"),
        row.Text("tipo"),
        row.Text("anoAcordao"),
        row.Text("titulo"),
        row.Text("numeroAcordao"),
        row.OptText("numeroAta"),
        row.Text("colegiado"),
        BrDate(FnRulings, row, "dataSessao"),
        row.Text("relator"),
        row.Text("situacao"),
        row.OptText("sumario"),
        row.OptText("urlArquivo"),
        row.OptText("urlArquivoPdf"),
        row.OptText("urlAcordao"));

    private static DebarredCompany DebarredOf(Item row) => new(
        row.Text("numeroProcessoFormatado"),
        row.Text("nome"),
        row.OptText("numeroRegistro"),
        row.OptText("municipio"),
        row.OptText("uf"),
        row.Text("numeroAcordaoFormatado"),
        BrDate(FnDebarred, row, "dataAcordao"),
        BrDate(FnDebarred, row, "dataTransitoEmJulgado"),
        BrDate(FnDebarred, row, "dataFinalSancao"),
        row.Text("linkDeliberacoesProcesso"),
        row.Text("linkAcompanhamentoProcesso"));
}
