using System.Net.Http;
using System.Text.Json;

namespace BrasilInterface.Apis;

/// <summary>Filter and paging options for <see cref="Transferegov.ListActionPlansAsync(ActionPlanQuery?, ClientOptions?)"/> (DEC-666).</summary>
public sealed record ActionPlanQuery(
    long? Year = null,
    string? BeneficiaryCnpj = null,
    long? Page = null);

/// <summary>One special transfer action plan without bank, branch or account fields (DEC-665).</summary>
public sealed record ActionPlan(
    long Id,
    string Code,
    long Year,
    string Modality,
    string Status,
    string BeneficiaryCnpj,
    string BeneficiaryName,
    string BeneficiaryUf,
    string ParliamentarianName,
    string AmendmentYear,
    string ParliamentarianCode,
    long AmendmentSequence,
    string AmendmentNumber,
    string AmendmentFormattedCode,
    string? PolicyAreas,
    string? BudgetDescription,
    string? ImpedimentReason,
    string CurrentExpenseAmount,
    string InvestmentAmount,
    long ProgramId);

/// <summary>One page of action plans with lookahead <see cref="HasMore"/> (DEC-667).</summary>
public sealed record ActionPlanPage(IReadOnlyList<ActionPlan> Items, bool HasMore);

/// <summary>TransfereGov special transfer action plans without bank data (transferegov.R1 to R8).</summary>
public static class Transferegov
{
    private const string Fn = "transferegov.listActionPlans";
    private const string DefaultRoot = "https://api.transferegov.gestao.gov.br";
    private const string Route = "/transferenciasespeciais/plano_acao_especial";
    private const int PageSize = 100;
    private const long YearMin = 2020;
    private const long YearMax = 9999;
    private const long PageMax = 1_000_000;
    private const string Select =
        "id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,"
        + "situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao,"
        + "uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao,"
        + "ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao,"
        + "sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao,"
        + "codigo_emenda_parlamentar_formatado_plano_acao,"
        + "codigo_descricao_areas_politicas_publicas_plano_acao,"
        + "descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao,"
        + "valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa";

    /// <summary>Lists special transfer action plans with default options.</summary>
    public static Task<ActionPlanPage> ListActionPlansAsync(ActionPlanQuery? query) =>
        ListActionPlansAsync(query, null);

    /// <summary>Lists special transfer action plans with client options.</summary>
    public static Task<ActionPlanPage> ListActionPlansAsync(ActionPlanQuery? query, ClientOptions? options) =>
        ListActionPlansAsync(query, options, Http.Shared);

    /// <summary>Lists special transfer action plans with default options and cancellation.</summary>
    public static Task<ActionPlanPage> ListActionPlansAsync(ActionPlanQuery? query, CancellationToken cancellationToken = default) =>
        ListActionPlansAsync(query, null, cancellationToken);

    /// <summary>Lists special transfer action plans with client options and cancellation.</summary>
    public static Task<ActionPlanPage> ListActionPlansAsync(ActionPlanQuery? query, ClientOptions? options, CancellationToken cancellationToken = default) =>
        ListActionPlansAsync(query, options, Http.Shared, cancellationToken);

    internal static async Task<ActionPlanPage> ListActionPlansAsync(
        ActionPlanQuery? query,
        ClientOptions? options,
        HttpClient http,
        CancellationToken cancellationToken = default)
    {
        Client client = Http.ClientOf(Fn, DefaultRoot, options);
        if (query is null)
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, "query", "transferegov.R1", "query must be an object");
        }

        long? year = query.Year is { } y ? CheckRange("year", y, YearMin, YearMax) : null;
        string? cnpj = query.BeneficiaryCnpj is { } c ? NormalizeCnpj(c) : null;
        long page = query.Page is { } p ? CheckRange("page", p, 1, PageMax) : 1;

        var parts = new List<string> { $"select={Select}" };
        if (year is { } fy)
        {
            parts.Add($"ano_plano_acao=eq.{fy}");
        }

        if (cnpj is { } fc)
        {
            parts.Add($"cnpj_beneficiario_plano_acao=eq.{fc}");
        }

        parts.Add("order=id_plano_acao.asc");
        parts.Add($"limit={PageSize + 1}");
        parts.Add($"offset={(page - 1) * PageSize}");
        string path = $"{Route}?{string.Join('&', parts)}";
        JsonElement? body = await Http.GetJsonAsync(http, client, path, cancellationToken, notFoundRule: "transferegov.R6").ConfigureAwait(false);
        if (body is not { ValueKind: JsonValueKind.Array } array)
        {
            throw Item.Mismatch(Fn);
        }

        var rows = new List<ActionPlan>();
        foreach (JsonElement item in array.EnumerateArray())
        {
            rows.Add(Row(new Item(Fn, item)));
        }

        bool hasMore = rows.Count > PageSize;
        IReadOnlyList<ActionPlan> items = hasMore ? rows.GetRange(0, PageSize) : rows;
        return new ActionPlanPage(items, hasMore);
    }

    private static long CheckRange(string field, long value, long min, long max) =>
        value < min || value > max
            ? throw BrasilInterfaceApiException.BadArgument(Fn, field, "transferegov.R1", $"{field} must be between {min} and {max}")
            : value;

    private static string NormalizeCnpj(string value)
    {
        if (!Text.WellFormed(value))
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, "beneficiaryCnpj", "transferegov.R1", "beneficiaryCnpj is not valid text");
        }

        if (!Text.WithinCap(value))
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, "beneficiaryCnpj", "transferegov.R1", "beneficiaryCnpj is over 256 code points");
        }

        string cleaned = StripSeparators(Text.Trimmed(value));
        if (!IsCnpjShape(cleaned))
        {
            throw BrasilInterfaceApiException.BadArgument(Fn, "beneficiaryCnpj", "transferegov.R1", "beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits");
        }

        return cleaned.ToUpperInvariant();
    }

    private static string StripSeparators(string s)
    {
        var sb = new System.Text.StringBuilder(s.Length);
        foreach (char c in s)
        {
            if (c is not ('.' or '/' or '-' or ' '))
            {
                sb.Append(c);
            }
        }

        return sb.ToString();
    }

    private static bool IsCnpjShape(string s)
    {
        if (s.Length != 14)
        {
            return false;
        }

        for (int i = 0; i < 12; i++)
        {
            if (!char.IsAsciiLetterOrDigit(s[i]))
            {
                return false;
            }
        }

        return char.IsAsciiDigit(s[12]) && char.IsAsciiDigit(s[13]);
    }

    private static ActionPlan Row(Item row) => new(
        row.OptCount("id_plano_acao") ?? throw Item.Mismatch(Fn),
        row.Text("codigo_plano_acao"),
        row.OptCount("ano_plano_acao") ?? throw Item.Mismatch(Fn),
        row.Text("modalidade_plano_acao"),
        row.Text("situacao_plano_acao"),
        row.Text("cnpj_beneficiario_plano_acao"),
        row.Text("nome_beneficiario_plano_acao"),
        row.Text("uf_beneficiario_plano_acao"),
        row.Text("nome_parlamentar_emenda_plano_acao"),
        row.Text("ano_emenda_parlamentar_plano_acao"),
        row.Text("codigo_parlamentar_emenda_plano_acao"),
        row.OptCount("sequencial_emenda_parlamentar_plano_acao") ?? throw Item.Mismatch(Fn),
        row.Text("numero_emenda_parlamentar_plano_acao"),
        row.Text("codigo_emenda_parlamentar_formatado_plano_acao"),
        row.OptText("codigo_descricao_areas_politicas_publicas_plano_acao"),
        row.OptText("descricao_programacao_orcamentaria_plano_acao"),
        row.OptText("motivo_impedimento_plano_acao"),
        row.DecimalText("valor_custeio_plano_acao"),
        row.DecimalText("valor_investimento_plano_acao"),
        row.OptCount("id_programa") ?? throw Item.Mismatch(Fn));
}
