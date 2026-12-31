using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace BrasilInterface.Apis;

/// <summary>One federal deputy row from GET /api/v2/deputados (camara.R5).</summary>
public sealed record DeputySummary(
    long Id,
    string Name,
    string Party,
    string Uf,
    long Legislature,
    string? Photo,
    string? Email);

/// <summary>Public details of one deputy from GET /api/v2/deputados/{deputyId} (camara.R6, DEC-501).</summary>
public sealed record Deputy(
    long Id,
    string Name,
    string CivilName,
    string Party,
    string Uf,
    long Legislature,
    string? Status,
    string? Email,
    string? Photo,
    string? Education,
    string? BirthUf,
    string? BirthCity,
    string? Website);

/// <summary>One legislative bill row from GET /api/v2/proposicoes (camara.R7).</summary>
public sealed record BillSummary(
    long Id,
    string BillType,
    long TypeCode,
    long Number,
    long Year,
    string Summary,
    string? PresentedAt);

/// <summary>One page of legislative bills from GET /api/v2/proposicoes (camara.R7).</summary>
public sealed record BillPage(IReadOnlyList<BillSummary> Items, bool HasMore);

/// <summary>Public details of one legislative bill from GET /api/v2/proposicoes/{billId} (camara.R7).</summary>
public sealed record Bill(
    long Id,
    string BillType,
    long TypeCode,
    long Number,
    long Year,
    string Summary,
    string? PresentedAt,
    string? TypeDescription,
    string? DetailedSummary,
    string? Keywords,
    string? Status,
    string? StatusBody,
    string? FullText);

/// <summary>Câmara dos Deputados Dados Abertos API v2 client (camara.R1 to R10).</summary>
public static class Camara
{
    private const string DefaultRoot = "https://dadosabertos.camara.leg.br";
    private const long MaxId = 9_007_199_254_740_991;
    private const long MinYear = 1900;
    private const long MaxYear = 2199;
    private static readonly Regex BillTypeForm = new(@"\A[A-Za-z]{1,10}\z", RegexOptions.CultureInvariant);

    /// <summary>List federal deputies of one UF (up to 100 per call).</summary>
    public static Task<IReadOnlyList<DeputySummary>> ListDeputiesAsync(string? uf) =>
        ListDeputiesAsync(uf, null);

    /// <summary>List federal deputies of one UF with client options.</summary>
    public static Task<IReadOnlyList<DeputySummary>> ListDeputiesAsync(string? uf, ClientOptions? options) =>
        ListDeputiesAsync(uf, options, Http.Shared);

    /// <summary>List federal deputies of one UF with cancellation.</summary>
    public static Task<IReadOnlyList<DeputySummary>> ListDeputiesAsync(string? uf, CancellationToken cancellationToken = default) =>
        ListDeputiesAsync(uf, null, cancellationToken);

    /// <summary>List federal deputies of one UF with options and cancellation.</summary>
    public static Task<IReadOnlyList<DeputySummary>> ListDeputiesAsync(string? uf, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListDeputiesAsync(uf, options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<DeputySummary>> ListDeputiesAsync(
        string? uf, ClientOptions? options, HttpClient http, CancellationToken cancellationToken = default)
    {
        const string fn = "camara.listDeputies";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        string code = Text.UfOf(fn, uf);
        string path = $"/api/v2/deputados?siglaUf={code}&itens=100&ordem=ASC&ordenarPor=nome";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "camara.R8").ConfigureAwait(false);
        return new Item(fn, body).Items("dados").Select(r => DeputySummaryOf(fn, r)).ToList();
    }

    /// <summary>Public details of one deputy by id, or null on HTTP 404.</summary>
    public static Task<Deputy?> GetDeputyAsync(long deputyId) => GetDeputyAsync(deputyId, null);

    /// <summary>Public details of one deputy by id with options.</summary>
    public static Task<Deputy?> GetDeputyAsync(long deputyId, ClientOptions? options) =>
        GetDeputyAsync(deputyId, options, Http.Shared);

    /// <summary>Public details of one deputy by id with cancellation.</summary>
    public static Task<Deputy?> GetDeputyAsync(long deputyId, CancellationToken cancellationToken = default) =>
        GetDeputyAsync(deputyId, null, cancellationToken);

    /// <summary>Public details of one deputy by id with options and cancellation.</summary>
    public static Task<Deputy?> GetDeputyAsync(long deputyId, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetDeputyAsync(deputyId, options, Http.Shared, cancellationToken);

    internal static async Task<Deputy?> GetDeputyAsync(
        long deputyId, ClientOptions? options, HttpClient http, CancellationToken cancellationToken = default)
    {
        const string fn = "camara.getDeputy";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        long id = CheckIntArg(fn, "deputyId", deputyId, 1, MaxId, "camara.R2");
        Reply reply = await Http.GetAsync(http, client, $"/api/v2/deputados/{id}", cancellationToken).ConfigureAwait(false);
        if (reply.Status == 404)
        {
            return null;
        }
        return DeputyOf(fn, new Item(fn, Http.JsonOf(reply.Text)).Obj("dados"));
    }

    /// <summary>List one page of legislative bills by type code, year and page (up to 100 per call).</summary>
    public static Task<BillPage> ListBillsAsync(string? billType, long year, long page) =>
        ListBillsAsync(billType, year, page, null);

    /// <summary>List one page of legislative bills by type code, year and page with options.</summary>
    public static Task<BillPage> ListBillsAsync(string? billType, long year, long page, ClientOptions? options) =>
        ListBillsAsync(billType, year, page, options, Http.Shared);

    /// <summary>List one page of legislative bills by type code, year and page with cancellation.</summary>
    public static Task<BillPage> ListBillsAsync(string? billType, long year, long page, CancellationToken cancellationToken = default) =>
        ListBillsAsync(billType, year, page, null, cancellationToken);

    /// <summary>List one page of legislative bills by type code, year and page with options and cancellation.</summary>
    public static Task<BillPage> ListBillsAsync(string? billType, long year, long page, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListBillsAsync(billType, year, page, options, Http.Shared, cancellationToken);

    internal static async Task<BillPage> ListBillsAsync(
        string? billType, long year, long page, ClientOptions? options, HttpClient http, CancellationToken cancellationToken = default)
    {
        const string fn = "camara.listBills";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        string kind = BillTypeOf(fn, billType);
        long validYear = CheckIntArg(fn, "year", year, MinYear, MaxYear, "camara.R3");
        long validPage = CheckIntArg(fn, "page", page, 1, MaxId, "camara.R3");
        string path = $"/api/v2/proposicoes?siglaTipo={kind}&ano={validYear}&pagina={validPage}&itens=100&ordem=ASC&ordenarPor=id";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "camara.R8").ConfigureAwait(false);
        var root = new Item(fn, body);
        IReadOnlyList<BillSummary> items = root.Items("dados").Select(r => BillSummaryOf(fn, r)).ToList();
        bool hasMore = false;
        foreach (Item link in root.Items("links"))
        {
            if (link.Text("rel") == "next")
            {
                hasMore = true;
            }
        }
        return new BillPage(items, hasMore);
    }

    /// <summary>Public details of one legislative bill by id, or null on HTTP 404.</summary>
    public static Task<Bill?> GetBillAsync(long billId) => GetBillAsync(billId, null);

    /// <summary>Public details of one legislative bill by id with options.</summary>
    public static Task<Bill?> GetBillAsync(long billId, ClientOptions? options) =>
        GetBillAsync(billId, options, Http.Shared);

    /// <summary>Public details of one legislative bill by id with cancellation.</summary>
    public static Task<Bill?> GetBillAsync(long billId, CancellationToken cancellationToken = default) =>
        GetBillAsync(billId, null, cancellationToken);

    /// <summary>Public details of one legislative bill by id with options and cancellation.</summary>
    public static Task<Bill?> GetBillAsync(long billId, ClientOptions? options, CancellationToken cancellationToken = default) =>
        GetBillAsync(billId, options, Http.Shared, cancellationToken);

    internal static async Task<Bill?> GetBillAsync(
        long billId, ClientOptions? options, HttpClient http, CancellationToken cancellationToken = default)
    {
        const string fn = "camara.getBill";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        long id = CheckIntArg(fn, "billId", billId, 1, MaxId, "camara.R2");
        Reply reply = await Http.GetAsync(http, client, $"/api/v2/proposicoes/{id}", cancellationToken).ConfigureAwait(false);
        if (reply.Status == 404)
        {
            return null;
        }
        return BillOf(fn, new Item(fn, Http.JsonOf(reply.Text)).Obj("dados"));
    }

    private static long CheckIntArg(string fn, string field, long value, long lo, long hi, string rule)
    {
        if (value < lo || value > hi)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} is out of range");
        }
        return value;
    }

    private static string BillTypeOf(string fn, string? value)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "billType", "camara.R3", "billType is over 256 code points");
        }
        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadInput(fn, "billType", "camara.R3", "billType is not valid text");
        }
        string raw = Text.Trimmed(value);
        if (!BillTypeForm.IsMatch(raw))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "billType", "camara.R3", "billType must be 1 to 10 ASCII letters");
        }
        return raw.ToUpperInvariant();
    }

    private static long ReqInt(string fn, Item row, string name, long lo)
    {
        long value = row.OptInt(name) ?? throw Item.Mismatch(fn);
        // OptInt already refuses a number above 2^53 - 1.
        if (value < lo || row.DecimalText(name) == "-0")
        {
            throw Item.Mismatch(fn);
        }
        return value;
    }

    private static DeputySummary DeputySummaryOf(string fn, Item row) =>
        new(
            ReqInt(fn, row, "id", 1),
            row.Text("nome"),
            row.Text("siglaPartido"),
            row.Text("siglaUf"),
            ReqInt(fn, row, "idLegislatura", 0),
            row.OptText("urlFoto"),
            row.OptText("email"));

    private static Deputy DeputyOf(string fn, Item row)
    {
        Item status = row.Obj("ultimoStatus");
        string? email = status.OptText("email");
        Item? cabinet = status.OptObj("gabinete");
        if (email is null && cabinet is not null)
        {
            email = cabinet.OptText("email");
        }
        return new Deputy(
            ReqInt(fn, row, "id", 1),
            status.Text("nome"),
            row.Text("nomeCivil"),
            status.Text("siglaPartido"),
            status.Text("siglaUf"),
            ReqInt(fn, status, "idLegislatura", 0),
            status.OptText("situacao"),
            email,
            status.OptText("urlFoto"),
            row.OptText("escolaridade"),
            row.OptText("ufNascimento"),
            row.OptText("municipioNascimento"),
            row.OptText("urlWebsite"));
    }

    private static BillSummary BillSummaryOf(string fn, Item row) =>
        new(
            ReqInt(fn, row, "id", 1),
            row.Text("siglaTipo"),
            ReqInt(fn, row, "codTipo", 0),
            ReqInt(fn, row, "numero", 0),
            ReqInt(fn, row, "ano", 0),
            row.Text("ementa"),
            row.OptText("dataApresentacao"));

    private static Bill BillOf(string fn, Item row)
    {
        Item? proc = row.OptObj("statusProposicao");
        return new Bill(
            ReqInt(fn, row, "id", 1),
            row.Text("siglaTipo"),
            ReqInt(fn, row, "codTipo", 0),
            ReqInt(fn, row, "numero", 0),
            ReqInt(fn, row, "ano", 0),
            row.Text("ementa"),
            row.OptText("dataApresentacao"),
            row.OptText("descricaoTipo"),
            row.OptText("ementaDetalhada"),
            row.OptText("keywords"),
            proc?.OptText("descricaoSituacao"),
            proc?.OptText("siglaOrgao"),
            row.OptText("urlInteiroTeor"));
    }
}
