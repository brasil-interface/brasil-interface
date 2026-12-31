using System.Net.Http;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>A São Paulo municipality audited by TCE-SP (tceSp.R3).</summary>
public sealed record TceSpMunicipality(string Slug, string Name);

/// <summary>Input record for <see cref="TceSp.ListRevenuesAsync(RevenueQuery?, ClientOptions?)"/> (tceSp.R2, DEC-682).</summary>
public sealed record RevenueQuery(string? Municipality, long Year, long Month);

/// <summary>
/// One monthly municipal revenue row from TCE-SP (tceSp.R4).
/// <see cref="Amount"/> stays verbatim in Brazilian format (e.g. <c>"3.792,38"</c>), without numeric conversion (DEC-681).
/// </summary>
public sealed record Revenue(
    string Agency,
    string Month,
    string Source,
    string Application,
    string Heading,
    string Subheading,
    string Amount);

/// <summary>
/// TCE-SP Transparência API: municipalities and monthly revenues (tceSp.R1 to R8).
/// Municipal expenses are excluded (PESSOA FÍSICA PII and size; DEC-680).
/// </summary>
public static class TceSp
{
    private const string DefaultRoot = "https://transparencia.tce.sp.gov.br";
    private const string RuleQuery = "tceSp.R2";
    private const int MaxCodePoints = 256;
    private const long YearMin = 2014;
    private const long YearMax = 2100;
    private const long MonthMin = 1;
    private const long MonthMax = 12;

    /// <summary>Lists São Paulo municipalities audited by TCE-SP, sorted ascending by <see cref="TceSpMunicipality.Slug"/>.</summary>
    public static Task<IReadOnlyList<TceSpMunicipality>> ListMunicipalitiesAsync() =>
        ListMunicipalitiesAsync(null);

    /// <summary>Lists São Paulo municipalities audited by TCE-SP, sorted ascending by <see cref="TceSpMunicipality.Slug"/>.</summary>
    public static Task<IReadOnlyList<TceSpMunicipality>> ListMunicipalitiesAsync(ClientOptions? options) =>
        ListMunicipalitiesAsync(options, Http.Shared);

    /// <summary>Lists São Paulo municipalities audited by TCE-SP until cancelled.</summary>
    public static Task<IReadOnlyList<TceSpMunicipality>> ListMunicipalitiesAsync(CancellationToken cancellationToken = default) =>
        ListMunicipalitiesAsync(null, cancellationToken);

    /// <summary>Lists São Paulo municipalities audited by TCE-SP until cancelled.</summary>
    public static Task<IReadOnlyList<TceSpMunicipality>> ListMunicipalitiesAsync(ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListMunicipalitiesAsync(options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<TceSpMunicipality>> ListMunicipalitiesAsync(ClientOptions? options, HttpClient http, CancellationToken cancellationToken = default)
    {
        const string fn = "tceSp.listMunicipalities";
        JsonElement? body = await Http.GetJsonAsync(http, Http.ClientOf(fn, DefaultRoot, options), "/api/json/municipios", cancellationToken).ConfigureAwait(false);
        return ListOf(fn, body, MunicipalityOf).OrderBy(m => m.Slug, StringComparer.Ordinal).ToList();
    }

    /// <summary>Lists monthly revenues for a TCE-SP municipality in server order.</summary>
    public static Task<IReadOnlyList<Revenue>> ListRevenuesAsync(RevenueQuery? query) =>
        ListRevenuesAsync(query, null);

    /// <summary>Lists monthly revenues for a TCE-SP municipality in server order.</summary>
    public static Task<IReadOnlyList<Revenue>> ListRevenuesAsync(RevenueQuery? query, ClientOptions? options) =>
        ListRevenuesAsync(query, options, Http.Shared);

    /// <summary>Lists monthly revenues for a TCE-SP municipality until cancelled.</summary>
    public static Task<IReadOnlyList<Revenue>> ListRevenuesAsync(RevenueQuery? query, CancellationToken cancellationToken = default) =>
        ListRevenuesAsync(query, null, cancellationToken);

    /// <summary>Lists monthly revenues for a TCE-SP municipality until cancelled.</summary>
    public static Task<IReadOnlyList<Revenue>> ListRevenuesAsync(RevenueQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListRevenuesAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<IReadOnlyList<Revenue>> ListRevenuesAsync(RevenueQuery? query, ClientOptions? options, HttpClient http, CancellationToken cancellationToken = default)
    {
        const string fn = "tceSp.listRevenues";
        Client client = Http.ClientOf(fn, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "query", RuleQuery, "query must not be null");
        }

        string slug = ValidateMunicipality(fn, query.Municipality);
        long year = ValidateRange(fn, query.Year, "year", YearMin, YearMax);
        long month = ValidateRange(fn, query.Month, "month", MonthMin, MonthMax);
        JsonElement? body = await Http.GetJsonAsync(http, client, $"/api/json/receitas/{slug}/{year}/{month}", cancellationToken).ConfigureAwait(false);
        return ListOf(fn, body, RevenueOf);
    }

    private static string ValidateMunicipality(string fn, string? raw)
    {
        if (raw is null)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "municipality", RuleQuery, "municipality must be a string");
        }

        if (raw.Length > MaxCodePoints && raw.EnumerateRunes().Count() > MaxCodePoints)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "municipality", RuleQuery, "municipality exceeds 256 code points");
        }

        string slug = AsciiLower(Text.Trimmed(raw));
        if (!IsSlug(slug))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "municipality", RuleQuery, "municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$");
        }

        return slug;
    }

    private static bool IsSlug(string value)
    {
        if (value.Length == 0 || value[0] == '-' || value[^1] == '-')
        {
            return false;
        }

        bool prevHyphen = false;
        foreach (char c in value)
        {
            bool isHyphen = c == '-';
            if (isHyphen && prevHyphen)
            {
                return false;
            }

            if (!isHyphen && c is not ((>= 'a' and <= 'z') or (>= '0' and <= '9')))
            {
                return false;
            }

            prevHyphen = isHyphen;
        }

        return true;
    }

    private static string AsciiLower(string value) =>
        string.Create(value.Length, value, static (chars, source) =>
        {
            for (int i = 0; i < source.Length; i++)
            {
                char c = source[i];
                chars[i] = c is >= 'A' and <= 'Z' ? (char)(c + ('a' - 'A')) : c;
            }
        });

    private static long ValidateRange(string fn, long value, string field, long lo, long hi)
    {
        if (value < lo || value > hi)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, RuleQuery, $"{field} must be between {lo} and {hi}");
        }

        return value;
    }

    private static TceSpMunicipality MunicipalityOf(Item raw) =>
        new(raw.Text("municipio"), raw.Text("municipio_extenso"));

    private static Revenue RevenueOf(Item raw) =>
        new(
            raw.Text("orgao"),
            raw.Text("mes"),
            raw.Text("ds_fonte_recurso"),
            raw.Text("ds_cd_aplicacao_fixo"),
            raw.Text("ds_alinea"),
            raw.Text("ds_subalinea"),
            raw.Text("vl_arrecadacao"));

    private static List<T> ListOf<T>(string fn, JsonElement? body, Func<Item, T> read) =>
        Item.ArrayOf(fn, body).Select(e => read(new Item(fn, e))).ToList();
}
