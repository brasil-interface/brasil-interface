using System.Globalization;
using System.Net.Http;
using System.Text;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10).</summary>
public static class Siconfi
{
    private const string DefaultRoot = "https://apidatalake.tesouro.gov.br";
    private const string Prefix = "/ords/siconfi/tt";
    private const int MaxPages = 20;
    private const long YearMin = 1;
    private const long YearMax = 9999;
    private const long EntityMin = 1;
    private const long EntityMax = 9_999_999;
    private const string FnEntities = "siconfi.listEntities";
    private const string FnRreo = "siconfi.getRreo";
    private const string FnRgf = "siconfi.getRgf";
    private const string FnDca = "siconfi.getDca";

    /// <summary>Options for <see cref="GetRreoAsync(long, long, long, GetRreoOptions?)"/>.</summary>
    public sealed record GetRreoOptions : ClientOptions
    {
        /// <summary>Standard or simplified statement.</summary>
        public StatementType StatementType { get; init; } = StatementType.Standard;

        /// <summary>Optional annex filter (<c>no_anexo</c>).</summary>
        public string? Annex { get; init; }
    }

    /// <summary>Options for <see cref="GetRgfAsync(long, long, long, string?, GetRgfOptions?)"/>.</summary>
    public sealed record GetRgfOptions : ClientOptions
    {
        /// <summary>Quadrimestral or semestral periodicity.</summary>
        public Periodicity Periodicity { get; init; } = Periodicity.Quadrimestral;

        /// <summary>Standard or simplified statement.</summary>
        public StatementType StatementType { get; init; } = StatementType.Standard;

        /// <summary>Optional annex filter (<c>no_anexo</c>).</summary>
        public string? Annex { get; init; }
    }

    /// <summary>Options for <see cref="GetDcaAsync(long, long, GetDcaOptions?)"/>.</summary>
    public sealed record GetDcaOptions : ClientOptions
    {
        /// <summary>Optional annex filter (<c>no_anexo</c>).</summary>
        public string? Annex { get; init; }
    }

    /// <summary>Lists all federative entities registered in SICONFI with default options.</summary>
    public static Task<IReadOnlyList<SiconfiEntity>> ListEntitiesAsync() =>
        ListEntitiesAsync(null);

    /// <summary>Lists all federative entities registered in SICONFI.</summary>
    public static Task<IReadOnlyList<SiconfiEntity>> ListEntitiesAsync(ClientOptions? options) =>
        ListEntitiesAsync(options, Http.Shared);

    internal static async Task<IReadOnlyList<SiconfiEntity>> ListEntitiesAsync(
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(FnEntities, DefaultRoot, options);
        List<Item> rows = await FetchAllAsync(http, client, $"{Prefix}/entes", cancellationToken).ConfigureAwait(false);
        return rows.Select(EntityOf).ToList();
    }

    /// <summary>Queries rows from the Summary Budget Execution Report (RREO) with default options.</summary>
    public static Task<IReadOnlyList<RreoEntry>> GetRreoAsync(long year, long period, long entityCode) =>
        GetRreoAsync(year, period, entityCode, null);

    /// <summary>Queries rows from the Summary Budget Execution Report (RREO).</summary>
    public static Task<IReadOnlyList<RreoEntry>> GetRreoAsync(long year, long period, long entityCode, GetRreoOptions? options) =>
        GetRreoAsync(year, period, entityCode, options, Http.Shared);

    internal static async Task<IReadOnlyList<RreoEntry>> GetRreoAsync(
        long year,
        long period,
        long entityCode,
        GetRreoOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        GetRreoOptions given = options ?? new GetRreoOptions();
        Client client = Http.ClientOf(FnRreo, DefaultRoot, given);
        if (!Enum.IsDefined(given.StatementType))
        {
            throw BrasilInterfaceApiException.BadArgument(FnRreo, "statementType", "siconfi.R4", "invalid statementType");
        }

        string? annex = AnnexOpt(FnRreo, given.Annex);
        WholeArg(FnRreo, "year", "siconfi.R4", year, YearMin, YearMax);
        WholeArg(FnRreo, "period", "siconfi.R4", period, 1, 6);
        WholeArg(FnRreo, "entityCode", "siconfi.R4", entityCode, EntityMin, EntityMax);
        string stmt = given.StatementType == StatementType.Simplified ? "RREO Simplificado" : "RREO";
        string path = $"{Prefix}/rreo?an_exercicio={year}&nr_periodo={period}&co_tipo_demonstrativo={EncodeValue(stmt)}&id_ente={entityCode}";
        if (annex is not null)
        {
            path += $"&no_anexo={EncodeValue(annex)}";
        }

        List<Item> rows = await FetchAllAsync(http, client, path, cancellationToken).ConfigureAwait(false);
        return rows.Select(RreoOf).ToList();
    }

    /// <summary>Queries rows from the Fiscal Management Report (RGF) with default options.</summary>
    public static Task<IReadOnlyList<RgfEntry>> GetRgfAsync(long year, long period, long entityCode, string? power) =>
        GetRgfAsync(year, period, entityCode, power, null);

    /// <summary>Queries rows from the Fiscal Management Report (RGF).</summary>
    public static Task<IReadOnlyList<RgfEntry>> GetRgfAsync(long year, long period, long entityCode, string? power, GetRgfOptions? options) =>
        GetRgfAsync(year, period, entityCode, power, options, Http.Shared);

    internal static async Task<IReadOnlyList<RgfEntry>> GetRgfAsync(
        long year,
        long period,
        long entityCode,
        string? power,
        GetRgfOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        GetRgfOptions given = options ?? new GetRgfOptions();
        Client client = Http.ClientOf(FnRgf, DefaultRoot, given);
        if (!Enum.IsDefined(given.Periodicity))
        {
            throw BrasilInterfaceApiException.BadArgument(FnRgf, "periodicity", "siconfi.R5", "invalid periodicity");
        }

        if (!Enum.IsDefined(given.StatementType))
        {
            throw BrasilInterfaceApiException.BadArgument(FnRgf, "statementType", "siconfi.R5", "invalid statementType");
        }

        string? annex = AnnexOpt(FnRgf, given.Annex);
        bool semestral = given.Periodicity == Periodicity.Semestral;
        string per = semestral ? "S" : "Q";
        long pMax = semestral ? 2 : 3;
        string stmt = given.StatementType == StatementType.Simplified ? "RGF Simplificado" : "RGF";
        WholeArg(FnRgf, "year", "siconfi.R5", year, YearMin, YearMax);
        WholeArg(FnRgf, "period", "siconfi.R5", period, 1, pMax);
        WholeArg(FnRgf, "entityCode", "siconfi.R5", entityCode, EntityMin, EntityMax);
        string pw = PowerArg(power);
        string path = $"{Prefix}/rgf?an_exercicio={year}&in_periodicidade={per}&nr_periodo={period}&co_tipo_demonstrativo={EncodeValue(stmt)}&co_poder={pw}&id_ente={entityCode}";
        if (annex is not null)
        {
            path += $"&no_anexo={EncodeValue(annex)}";
        }

        List<Item> rows = await FetchAllAsync(http, client, path, cancellationToken).ConfigureAwait(false);
        return rows.Select(RgfOf).ToList();
    }

    /// <summary>Queries rows from the Annual Accounts Statement (DCA) with default options.</summary>
    public static Task<IReadOnlyList<DcaEntry>> GetDcaAsync(long year, long entityCode) =>
        GetDcaAsync(year, entityCode, null);

    /// <summary>Queries rows from the Annual Accounts Statement (DCA).</summary>
    public static Task<IReadOnlyList<DcaEntry>> GetDcaAsync(long year, long entityCode, GetDcaOptions? options) =>
        GetDcaAsync(year, entityCode, options, Http.Shared);

    internal static async Task<IReadOnlyList<DcaEntry>> GetDcaAsync(
        long year,
        long entityCode,
        GetDcaOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        GetDcaOptions given = options ?? new GetDcaOptions();
        Client client = Http.ClientOf(FnDca, DefaultRoot, given);
        string? annex = AnnexOpt(FnDca, given.Annex);
        WholeArg(FnDca, "year", "siconfi.R6", year, YearMin, YearMax);
        WholeArg(FnDca, "entityCode", "siconfi.R6", entityCode, EntityMin, EntityMax);
        string path = $"{Prefix}/dca?an_exercicio={year}&id_ente={entityCode}";
        if (annex is not null)
        {
            path += $"&no_anexo={EncodeValue(annex)}";
        }

        List<Item> rows = await FetchAllAsync(http, client, path, cancellationToken).ConfigureAwait(false);
        return rows.Select(DcaOf).ToList();
    }

    private static async Task<List<Item>> FetchAllAsync(HttpClient http, Client client, string path, CancellationToken cancellationToken)
    {
        var output = new List<Item>();
        int offset = 0;
        char sep = path.Contains('?', StringComparison.Ordinal) ? '&' : '?';
        for (int page = 0; page < MaxPages; page++)
        {
            string pagePath = offset == 0 ? path : $"{path}{sep}offset={offset}";
            JsonElement? body = await Http.GetJsonAsync(http, client, pagePath, cancellationToken, notFoundRule: "siconfi.R9").ConfigureAwait(false);
            if (body is not JsonElement root || root.ValueKind != JsonValueKind.Object)
            {
                throw new BrasilInterfaceApiException(ApiErrorKind.Upstream, client.Fn, "siconfi.R2", $"{client.Fn}: reply is not an object");
            }

            if (!root.TryGetProperty("items", out _) || !root.TryGetProperty("hasMore", out JsonElement hasMoreEl) || hasMoreEl.ValueKind is not (JsonValueKind.True or JsonValueKind.False))
            {
                throw new BrasilInterfaceApiException(ApiErrorKind.Upstream, client.Fn, "siconfi.R2", $"{client.Fn}: reply missing items or hasMore");
            }

            bool hasMore = hasMoreEl.GetBoolean();
            List<Item> items = new Item(client.Fn, body).Items("items").ToList();
            if (hasMore && items.Count == 0)
            {
                throw new BrasilInterfaceApiException(ApiErrorKind.Upstream, client.Fn, "siconfi.R2", $"{client.Fn}: empty page with hasMore=true");
            }

            output.AddRange(items);
            if (!hasMore)
            {
                return output;
            }

            offset += items.Count;
        }

        throw new BrasilInterfaceApiException(ApiErrorKind.Upstream, client.Fn, "siconfi.R2", $"{client.Fn}: too many pages");
    }

    private static void WholeArg(string fn, string field, string rule, long value, long lo, long hi)
    {
        if (value < lo || value > hi)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, field, rule, $"{field} must be between {lo} and {hi}");
        }
    }

    private static string? AnnexOpt(string fn, string? value)
    {
        if (value is null)
        {
            return null;
        }

        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "annex", "siconfi.R7", "annex is over 256 code points");
        }

        if (!Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "annex", "siconfi.R7", "annex must be valid text");
        }

        string text = Text.Trimmed(value);
        if (text.Length == 0)
        {
            throw BrasilInterfaceApiException.BadArgument(fn, "annex", "siconfi.R7", "annex is empty");
        }

        return text;
    }

    private static string PowerArg(string? value)
    {
        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(FnRgf, "power", "siconfi.R5", "power is over 256 code points");
        }

        if (value is null || !Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadInput(FnRgf, "power", "siconfi.R5", "power is not valid text");
        }

        string text = Text.Trimmed(value).ToUpperInvariant();
        if (text is not ("E" or "L" or "J" or "M" or "D"))
        {
            throw BrasilInterfaceApiException.BadArgument(FnRgf, "power", "siconfi.R5", "power must be E, L, J, M or D");
        }

        return text;
    }

    private static string EncodeValue(string text)
    {
        var sb = new StringBuilder();
        foreach (byte b in Encoding.UTF8.GetBytes(text))
        {
            if (b < 0x80 && (char.IsAsciiLetterOrDigit((char)b) || b is (byte)'-' or (byte)'.' or (byte)'_' or (byte)'~'))
            {
                sb.Append((char)b);
            }
            else
            {
                sb.Append('%').Append(b.ToString("X2", CultureInfo.InvariantCulture));
            }
        }

        return sb.ToString();
    }

    private static long Count(string fn, Item row, string key) =>
        row.OptCount(key) ?? throw Item.Mismatch(fn);

    private static bool CapitalOf(string raw)
    {
        string text = Text.Trimmed(raw);
        return text switch
        {
            "1" => true,
            "0" => false,
            _ => throw new BrasilInterfaceApiException(ApiErrorKind.Upstream, FnEntities, "siconfi.R3", $"{FnEntities}: invalid capital flag"),
        };
    }

    private static SiconfiEntity EntityOf(Item row) =>
        new(
            Count(FnEntities, row, "cod_ibge"),
            row.Text("ente"),
            CapitalOf(row.Text("capital")),
            row.Text("regiao"),
            row.OptText("uf"),
            row.Text("esfera"),
            Count(FnEntities, row, "exercicio"),
            Count(FnEntities, row, "populacao"),
            row.Text("cnpj"));

    private static RreoEntry RreoOf(Item row) =>
        new(
            Count(FnRreo, row, "exercicio"),
            row.Text("demonstrativo"),
            Count(FnRreo, row, "periodo"),
            row.Text("periodicidade"),
            row.Text("instituicao"),
            Count(FnRreo, row, "cod_ibge"),
            row.Text("uf"),
            Count(FnRreo, row, "populacao"),
            row.Text("anexo"),
            row.Text("esfera"),
            row.Text("rotulo"),
            row.Text("coluna"),
            row.Text("cod_conta"),
            row.Text("conta"),
            row.DecimalText("valor"));

    private static RgfEntry RgfOf(Item row) =>
        new(
            Count(FnRgf, row, "exercicio"),
            Count(FnRgf, row, "periodo"),
            row.Text("periodicidade"),
            row.Text("instituicao"),
            Count(FnRgf, row, "cod_ibge"),
            row.Text("uf"),
            row.Text("co_poder"),
            Count(FnRgf, row, "populacao"),
            row.Text("anexo"),
            row.Text("esfera"),
            row.Text("rotulo"),
            row.Text("coluna"),
            row.Text("cod_conta"),
            row.Text("conta"),
            row.DecimalText("valor"));

    private static DcaEntry DcaOf(Item row) =>
        new(
            Count(FnDca, row, "exercicio"),
            row.Text("instituicao"),
            Count(FnDca, row, "cod_ibge"),
            row.Text("uf"),
            row.Text("anexo"),
            row.Text("rotulo"),
            row.Text("coluna"),
            row.Text("cod_conta"),
            row.Text("conta"),
            row.DecimalText("valor"),
            Count(FnDca, row, "populacao"));
}
