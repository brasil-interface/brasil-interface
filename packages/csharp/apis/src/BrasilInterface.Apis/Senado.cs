using System.Net.Http;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>Public identification details of a senator (senado.R5, senado.R6, DEC-512).</summary>
public sealed record Senator(
    string Code,
    string Name,
    string FullName,
    string Gender,
    string? Party,
    string Uf,
    Uri? PhotoUrl,
    Uri? PageUrl,
    string? Email);

/// <summary>Identification and basic details of a legislative matter (senado.R7).</summary>
public sealed record Matter(
    string Code,
    string Identification,
    string Subtype,
    string SubtypeDescription,
    string Number,
    string Year,
    bool InProgress,
    string? Summary,
    string? Author,
    string? PresentedOn);

/// <summary>Senado Federal Open Data API client (senado.R1 to R10).</summary>
public static class Senado
{
    private const string DefaultRoot = "https://legis.senado.leg.br";
    private const long MaxCode = 9_007_199_254_740_991L;

    /// <summary>List senators currently in office with default options.</summary>
    public static Task<IReadOnlyList<Senator>> ListSenatorsAsync() =>
        ListSenatorsAsync(null);

    /// <summary>List senators currently in office.</summary>
    public static Task<IReadOnlyList<Senator>> ListSenatorsAsync(ClientOptions? options) =>
        ListSenatorsAsync(options, Http.Shared);

    /// <summary>List senators currently in office with default options, until the token is cancelled.</summary>
    public static Task<IReadOnlyList<Senator>> ListSenatorsAsync(CancellationToken cancellationToken = default) =>
        ListSenatorsAsync(null, cancellationToken);

    /// <summary>List senators currently in office, until the token is cancelled.</summary>
    public static Task<IReadOnlyList<Senator>> ListSenatorsAsync(ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListSenatorsAsync(options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<Senator>> ListSenatorsAsync(
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        const string fn = "senado.listSenators";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        JsonElement? body = await Http.GetJsonAsync(http, client, "/dadosabertos/senador/lista/atual.json", cancellationToken, notFoundRule: "senado.R8").ConfigureAwait(false);
        JsonElement root = ReqObj(fn, ReqObj(fn, body), "ListaParlamentarEmExercicio");
        JsonElement ps = ReqObj(fn, root, "Parlamentares");
        if (!ps.TryGetProperty("Parlamentar", out JsonElement list) || list.ValueKind != JsonValueKind.Array)
        {
            throw Item.Mismatch(fn);
        }

        var result = new List<Senator>();
        foreach (JsonElement item in list.EnumerateArray())
        {
            result.Add(SenatorOf(fn, item));
        }

        return result;
    }

    /// <summary>Look up a senator by numeric code with default options.</summary>
    public static Task<Senator?> GetSenatorAsync(long code) =>
        GetSenatorAsync(code, null);

    /// <summary>Look up a senator by numeric code.</summary>
    public static Task<Senator?> GetSenatorAsync(long code, ClientOptions? options) =>
        GetSenatorAsync(code, options, Http.Shared);

    /// <summary>Look up a senator by numeric code with default options, until the token is cancelled.</summary>
    public static Task<Senator?> GetSenatorAsync(long code, CancellationToken cancellationToken = default) =>
        GetSenatorAsync(code, null, cancellationToken);

    /// <summary>Look up a senator by numeric code, until the token is cancelled.</summary>
    public static Task<Senator?> GetSenatorAsync(long code, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetSenatorAsync(code, options, Http.Shared, cancellationToken);

    internal static async Task<Senator?> GetSenatorAsync(
        long code,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        const string fn = "senado.getSenator";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        CheckCode(fn, code);
        JsonElement? body = await Http.GetJsonAsync(http, client, $"/dadosabertos/senador/{code}.json", cancellationToken, notFoundRule: "senado.R8").ConfigureAwait(false);
        JsonElement det = ReqObj(fn, ReqObj(fn, body), "DetalheParlamentar");
        if (!det.TryGetProperty("Parlamentar", out JsonElement parl) || parl.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        return SenatorOf(fn, parl);
    }

    /// <summary>Look up a legislative matter by numeric code with default options.</summary>
    public static Task<Matter?> GetMatterAsync(long code) =>
        GetMatterAsync(code, null);

    /// <summary>Look up a legislative matter by numeric code.</summary>
    public static Task<Matter?> GetMatterAsync(long code, ClientOptions? options) =>
        GetMatterAsync(code, options, Http.Shared);

    /// <summary>Look up a legislative matter by numeric code with default options, until the token is cancelled.</summary>
    public static Task<Matter?> GetMatterAsync(long code, CancellationToken cancellationToken = default) =>
        GetMatterAsync(code, null, cancellationToken);

    /// <summary>Look up a legislative matter by numeric code, until the token is cancelled.</summary>
    public static Task<Matter?> GetMatterAsync(long code, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetMatterAsync(code, options, Http.Shared, cancellationToken);

    internal static async Task<Matter?> GetMatterAsync(
        long code,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        const string fn = "senado.getMatter";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        CheckCode(fn, code);
        JsonElement? body = await Http.GetJsonAsync(http, client, $"/dadosabertos/materia/{code}.json", cancellationToken, notFoundRule: "senado.R8").ConfigureAwait(false);
        JsonElement det = ReqObj(fn, ReqObj(fn, body), "DetalheMateria");
        if (!det.TryGetProperty("Materia", out JsonElement mat) || mat.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        return MatterOf(fn, mat);
    }

    private static void CheckCode(string fn, long code)
    {
        if (code < 1 || code > MaxCode)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "code", "senado.R1", "code must be an integer from 1 to 2^53 - 1");
        }
    }

    private static JsonElement ReqObj(string fn, JsonElement? value) =>
        value is { ValueKind: JsonValueKind.Object } obj ? obj : throw Item.Mismatch(fn);

    private static JsonElement ReqObj(string fn, JsonElement obj, string key) =>
        obj.TryGetProperty(key, out JsonElement prop) && prop.ValueKind == JsonValueKind.Object ? prop : throw Item.Mismatch(fn);

    private static string ReqStr(string fn, JsonElement obj, string key) =>
        obj.TryGetProperty(key, out JsonElement prop) && prop.ValueKind == JsonValueKind.String
            ? prop.GetString()!
            : throw Item.Mismatch(fn);

    private static string? OptStr(string fn, JsonElement? obj, string key)
    {
        if (obj is null || !obj.Value.TryGetProperty(key, out JsonElement prop) || prop.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        return prop.ValueKind == JsonValueKind.String ? prop.GetString() : throw Item.Mismatch(fn);
    }

    private static string? OptDate(string fn, JsonElement? obj, string key)
    {
        string? value = OptStr(fn, obj, key);
        if (value is not null && IsoDate.ParseDay(value) is null)
        {
            throw Item.Mismatch(fn);
        }

        return value;
    }

    private static Uri? OptUri(string fn, JsonElement? obj, string key)
    {
        string? value = OptStr(fn, obj, key);
        if (value is null)
        {
            return null;
        }

        return Uri.TryCreate(value, UriKind.Absolute, out Uri? uri) ? uri : throw Item.Mismatch(fn);
    }

    private static Senator SenatorOf(string fn, JsonElement holder)
    {
        JsonElement ip = ReqObj(fn, ReqObj(fn, holder), "IdentificacaoParlamentar");
        return new Senator(
            ReqStr(fn, ip, "CodigoParlamentar"),
            ReqStr(fn, ip, "NomeParlamentar"),
            ReqStr(fn, ip, "NomeCompletoParlamentar"),
            ReqStr(fn, ip, "SexoParlamentar"),
            OptStr(fn, ip, "SiglaPartidoParlamentar"),
            ReqStr(fn, ip, "UfParlamentar"),
            OptUri(fn, ip, "UrlFotoParlamentar"),
            OptUri(fn, ip, "UrlPaginaParlamentar"),
            OptStr(fn, ip, "EmailParlamentar"));
    }

    private static Matter MatterOf(string fn, JsonElement raw)
    {
        JsonElement m = ReqObj(fn, raw);
        JsonElement im = ReqObj(fn, m, "IdentificacaoMateria");
        JsonElement? db = null;
        if (m.TryGetProperty("DadosBasicosMateria", out JsonElement dbProp) && dbProp.ValueKind != JsonValueKind.Null)
        {
            db = ReqObj(fn, dbProp);
        }

        string tram = ReqStr(fn, im, "IndicadorTramitando");
        bool inProgress = tram switch
        {
            "Sim" => true,
            "Não" => false,
            _ => throw Item.Mismatch(fn),
        };

        return new Matter(
            ReqStr(fn, im, "CodigoMateria"),
            ReqStr(fn, im, "DescricaoIdentificacaoMateria"),
            ReqStr(fn, im, "SiglaSubtipoMateria"),
            ReqStr(fn, im, "DescricaoSubtipoMateria"),
            ReqStr(fn, im, "NumeroMateria"),
            ReqStr(fn, im, "AnoMateria"),
            inProgress,
            OptStr(fn, db, "EmentaMateria"),
            OptStr(fn, db, "Autor"),
            OptDate(fn, db, "DataApresentacao"));
    }
}
