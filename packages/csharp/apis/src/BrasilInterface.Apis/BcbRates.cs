using System.Globalization;
using System.Net.Http;
using System.Text;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>Query parameters for <see cref="BcbRates.ListHomeLoanRatesAsync(HomeLoanRatesQuery?, ClientOptions?)"/>.</summary>
public sealed record HomeLoanRatesQuery(string? YearMonth, string? Modality = null, long? Page = null);

/// <summary>One monthly home-loan average rate row (<c>tipoModalidade = 'M'</c>, not a credit offer).</summary>
public sealed record HomeLoanRate(
    string YearMonth,
    string MonthLabel,
    string Modality,
    long Position,
    string Institution,
    string Cnpj8,
    string RatePerMonth,
    string RatePerYear);

/// <summary>One page of up to 100 monthly home-loan interest rates (bcbRates.R5).</summary>
public sealed record HomeLoanRatePage(IReadOnlyList<HomeLoanRate> Items, bool HasMore);

/// <summary>Query parameters for <see cref="BcbRates.ListDailyRatesAsync(DailyRatesQuery?, ClientOptions?)"/>.</summary>
public sealed record DailyRatesQuery(string? StartDate, string? Segment = null, string? Modality = null, long? Page = null);

/// <summary>One daily average interest rate row (<c>tipoModalidade = 'D'</c>, not a credit offer).</summary>
public sealed record DailyRate(
    string StartDate,
    string EndDate,
    string Segment,
    string Modality,
    long Position,
    string Institution,
    string Cnpj8,
    string RatePerMonth,
    string RatePerYear);

/// <summary>One page of up to 100 daily interest rates (bcbRates.R10).</summary>
public sealed record DailyRatePage(IReadOnlyList<DailyRate> Items, bool HasMore);

/// <summary>One available daily period from <c>ConsultaDatas</c> (newest first, bcbRates.R11).</summary>
public sealed record DailyPeriod(string StartDate, string EndDate);

/// <summary>Banco Central Olinda <c>taxaJuros</c> v2 interest rate clients (bcbRates.R1 to R11).</summary>
public static class BcbRates
{
    private const string FnHome = "bcbRates.listHomeLoanRates";
    private const string FnDaily = "bcbRates.listDailyRates";
    private const string FnPeriods = "bcbRates.listDailyPeriods";
    private const string DefaultRoot = "https://olinda.bcb.gov.br";
    private const string HomePath = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes";
    private const string DailyPath = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo";
    private const string PeriodsPath = "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas";
    private const int PageSize = 100;
    private const long MaxPage = 10_000_000L;
    private const string Unreserved = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~";

    /// <summary>Lists one page of monthly home-loan average rates with default options.</summary>
    public static Task<HomeLoanRatePage> ListHomeLoanRatesAsync(HomeLoanRatesQuery? query) =>
        ListHomeLoanRatesAsync(query, null);

    /// <summary>Lists one page of monthly home-loan average rates.</summary>
    public static Task<HomeLoanRatePage> ListHomeLoanRatesAsync(HomeLoanRatesQuery? query, ClientOptions? options) =>
        ListHomeLoanRatesAsync(query, options, Http.Shared);

    /// <summary>Lists one page of monthly home-loan average rates, until cancelled.</summary>
    public static Task<HomeLoanRatePage> ListHomeLoanRatesAsync(HomeLoanRatesQuery? query, CancellationToken cancellationToken = default) =>
        ListHomeLoanRatesAsync(query, null, cancellationToken);

    /// <summary>Lists one page of monthly home-loan average rates, until cancelled.</summary>
    public static Task<HomeLoanRatePage> ListHomeLoanRatesAsync(HomeLoanRatesQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListHomeLoanRatesAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<HomeLoanRatePage> ListHomeLoanRatesAsync(
        HomeLoanRatesQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnHome, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(FnHome, "query", "bcbRates.R1", $"{FnHome}: query is null");
        }

        string yearMonth = CheckText(FnHome, "yearMonth", "bcbRates.R1", query.YearMonth);
        if (!IsYearMonth(yearMonth))
        {
            throw BrasilInterfaceApiException.BadArgument(FnHome, "yearMonth", "bcbRates.R1", $"{FnHome}: yearMonth must match YYYY-MM");
        }

        string? modality = query.Modality is null ? null : CheckText(FnHome, "modality", "bcbRates.R2", query.Modality);
        long page = CheckPage(FnHome, query.Page);
        string filter = "anoMes%20eq%20%27" + LiteralOf(yearMonth) + "%27";
        if (modality is not null)
        {
            filter += "%20and%20Modalidade%20eq%20%27" + LiteralOf(modality) + "%27";
        }

        long skip = (page - 1L) * PageSize;
        string path = $"{HomePath}?$filter={filter}&$top={PageSize + 1}&$skip={skip}&$format=json";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "bcbRates.R6").ConfigureAwait(false);
        List<HomeLoanRate> rows = new Item(FnHome, body).Items("value").Select(HomeLoanRow).ToList();
        bool hasMore = rows.Count > PageSize;
        return new HomeLoanRatePage(hasMore ? rows.GetRange(0, PageSize) : rows, hasMore);
    }

    /// <summary>Lists one page of daily average interest rates with default options.</summary>
    public static Task<DailyRatePage> ListDailyRatesAsync(DailyRatesQuery? query) =>
        ListDailyRatesAsync(query, null);

    /// <summary>Lists one page of daily average interest rates.</summary>
    public static Task<DailyRatePage> ListDailyRatesAsync(DailyRatesQuery? query, ClientOptions? options) =>
        ListDailyRatesAsync(query, options, Http.Shared);

    /// <summary>Lists one page of daily average interest rates, until cancelled.</summary>
    public static Task<DailyRatePage> ListDailyRatesAsync(DailyRatesQuery? query, CancellationToken cancellationToken = default) =>
        ListDailyRatesAsync(query, null, cancellationToken);

    /// <summary>Lists one page of daily average interest rates, until cancelled.</summary>
    public static Task<DailyRatePage> ListDailyRatesAsync(DailyRatesQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListDailyRatesAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<DailyRatePage> ListDailyRatesAsync(
        DailyRatesQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnDaily, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(FnDaily, "query", "bcbRates.R1", $"{FnDaily}: query is null");
        }

        string startDate = CheckText(FnDaily, "startDate", "bcbRates.R9", query.StartDate);
        if (!DateOnly.TryParseExact(startDate, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out _))
        {
            throw BrasilInterfaceApiException.BadArgument(FnDaily, "startDate", "bcbRates.R9", $"{FnDaily}: startDate must be a real YYYY-MM-DD");
        }

        string? segment = query.Segment is null ? null : CheckText(FnDaily, "segment", "bcbRates.R9", query.Segment);
        string? modality = query.Modality is null ? null : CheckText(FnDaily, "modality", "bcbRates.R2", query.Modality);
        long page = CheckPage(FnDaily, query.Page);
        string filter = "InicioPeriodo%20eq%20%27" + LiteralOf(startDate) + "%27";
        if (segment is not null)
        {
            filter += "%20and%20Segmento%20eq%20%27" + LiteralOf(segment) + "%27";
        }

        if (modality is not null)
        {
            filter += "%20and%20Modalidade%20eq%20%27" + LiteralOf(modality) + "%27";
        }

        long skip = (page - 1L) * PageSize;
        string path = $"{DailyPath}?$filter={filter}&$top={PageSize + 1}&$skip={skip}&$format=json";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "bcbRates.R6").ConfigureAwait(false);
        List<DailyRate> rows = new Item(FnDaily, body).Items("value").Select(DailyRow).ToList();
        bool hasMore = rows.Count > PageSize;
        return new DailyRatePage(hasMore ? rows.GetRange(0, PageSize) : rows, hasMore);
    }

    /// <summary>Lists available daily periods with default options.</summary>
    public static Task<IReadOnlyList<DailyPeriod>> ListDailyPeriodsAsync() =>
        ListDailyPeriodsAsync(null);

    /// <summary>Lists available daily periods.</summary>
    public static Task<IReadOnlyList<DailyPeriod>> ListDailyPeriodsAsync(ClientOptions? options) =>
        ListDailyPeriodsAsync(options, Http.Shared);

    /// <summary>Lists available daily periods, until cancelled.</summary>
    public static Task<IReadOnlyList<DailyPeriod>> ListDailyPeriodsAsync(CancellationToken cancellationToken = default) =>
        ListDailyPeriodsAsync(null, cancellationToken);

    /// <summary>Lists available daily periods, until cancelled.</summary>
    public static Task<IReadOnlyList<DailyPeriod>> ListDailyPeriodsAsync(ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListDailyPeriodsAsync(options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<DailyPeriod>> ListDailyPeriodsAsync(
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnPeriods, DefaultRoot, options);
        string path = $"{PeriodsPath}?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "bcbRates.R6").ConfigureAwait(false);
        return new Item(FnPeriods, body).Items("value").Select(PeriodRow).ToList();
    }

    private static bool IsYearMonth(string value) =>
        value.Length == 7
        && value[4] == '-'
        && char.IsAsciiDigit(value[0])
        && char.IsAsciiDigit(value[1])
        && char.IsAsciiDigit(value[2])
        && char.IsAsciiDigit(value[3])
        && ((value[5] == '0' && value[6] >= '1' && value[6] <= '9') || (value[5] == '1' && value[6] >= '0' && value[6] <= '2'));

    private static long CheckPage(string fn, long? raw)
    {
        long page = raw ?? 1L;
        if (page < 1L || page > MaxPage)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "page", "bcbRates.R3", $"{fn}: page must be between 1 and {MaxPage}");
        }

        return page;
    }

    private static string CheckText(string fn, string field, string rule, string? value)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{fn}: {field} is over 256 code points");
        }

        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadInput(fn, field, rule, $"{fn}: {field} is not valid text");
        }

        string text = Text.Trimmed(value);
        if (text.Length == 0)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{fn}: {field} is empty");
        }

        return text;
    }

    private static string LiteralOf(string value)
    {
        var outText = new StringBuilder();
        foreach (byte b in Encoding.UTF8.GetBytes(value.Replace("'", "''", StringComparison.Ordinal)))
        {
            if (b < 0x80 && Unreserved.Contains((char)b, StringComparison.Ordinal))
            {
                outText.Append((char)b);
            }
            else
            {
                outText.Append(CultureInfo.InvariantCulture, $"%{b:X2}");
            }
        }

        return outText.ToString();
    }

    private static HomeLoanRate HomeLoanRow(Item row) => new(
        row.Text("anoMes"),
        row.Text("Mes"),
        row.Text("Modalidade"),
        row.OptCount("Posicao") ?? throw Item.Mismatch(FnHome),
        row.Text("InstituicaoFinanceira"),
        row.Text("cnpj8"),
        row.DecimalText("TaxaJurosAoMes"),
        row.DecimalText("TaxaJurosAoAno"));

    private static DailyRate DailyRow(Item row) => new(
        row.Text("InicioPeriodo"),
        row.Text("FimPeriodo"),
        row.Text("Segmento"),
        row.Text("Modalidade"),
        row.OptCount("Posicao") ?? throw Item.Mismatch(FnDaily),
        row.Text("InstituicaoFinanceira"),
        row.Text("cnpj8"),
        row.DecimalText("TaxaJurosAoMes"),
        row.DecimalText("TaxaJurosAoAno"));

    private static DailyPeriod PeriodRow(Item row) => new(
        row.Text("inicioPeriodo"),
        row.Text("fimPeriodo"));
}
