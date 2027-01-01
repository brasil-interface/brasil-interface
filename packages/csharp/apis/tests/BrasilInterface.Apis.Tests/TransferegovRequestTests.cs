using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the Transferegov client sends, what it refuses to send, and where a page ends (transferegov.R1 to R8).</summary>
public class TransferegovRequestTests
{
    private const string Fn = "transferegov.listActionPlans";
    private const string GoodCnpj = "12.abc.345/01de-35";
    private const string Row = """{"id_plano_acao":1,"codigo_plano_acao":"c","ano_plano_acao":2024,"modalidade_plano_acao":"mo","situacao_plano_acao":"s","cnpj_beneficiario_plano_acao":"cn","nome_beneficiario_plano_acao":"n","uf_beneficiario_plano_acao":"MG","nome_parlamentar_emenda_plano_acao":"p","ano_emenda_parlamentar_plano_acao":"2023","codigo_parlamentar_emenda_plano_acao":"cp","sequencial_emenda_parlamentar_plano_acao":2,"numero_emenda_parlamentar_plano_acao":"ne","codigo_emenda_parlamentar_formatado_plano_acao":"cf","codigo_descricao_areas_politicas_publicas_plano_acao":"a","descricao_programacao_orcamentaria_plano_acao":"b","motivo_impedimento_plano_acao":"i","valor_custeio_plano_acao":1.50,"valor_investimento_plano_acao":2.0,"id_programa":3}""";

    private static Task Bad(string field, ActionPlanQuery? query) =>
        Refused.ArgumentAsync(Fn, field, "transferegov.R1", http => Transferegov.ListActionPlansAsync(query, null, http));

    private static Task<string> Url(ActionPlanQuery query) => Refused.UrlAsync("[]", http => Transferegov.ListActionPlansAsync(query, null, http));

    [Fact]
    public async Task ABadQueryNamesItsField()
    {
        await Bad("query", null);
        await Bad("year", new(Year: 2019));
        await Bad("year", new(Year: 10000));
        await Bad("beneficiaryCnpj", new(BeneficiaryCnpj: GoodCnpj.PadRight(257)));
        await Bad("beneficiaryCnpj", new(BeneficiaryCnpj: "1122233300018"));
        await Bad("beneficiaryCnpj", new(BeneficiaryCnpj: "1122233300018\uD800"));
        await Bad("page", new(Page: 0));
        await Bad("page", new(Page: 1_000_001));
    }

    [Fact]
    public async Task TheUrlHasTheFiltersAndTheRowsToSkip()
    {
        Assert.EndsWith("id_programa&order=id_plano_acao.asc&limit=101&offset=0", await Url(new()), StringComparison.Ordinal);
        Assert.EndsWith(
            "id_programa&ano_plano_acao=eq.9999&cnpj_beneficiario_plano_acao=eq.12ABC34501DE35&order=id_plano_acao.asc&limit=101&offset=99999900",
            await Url(new(9999, GoodCnpj, 1_000_000)),
            StringComparison.Ordinal);
        Assert.Contains("&ano_plano_acao=eq.2020&", await Url(new(2020)), StringComparison.Ordinal);
    }

    [Theory]
    [InlineData(100, 100, false)]
    [InlineData(101, 100, true)]
    public async Task OnlyARowOver100MeansAnotherPage(int sent, int read, bool more)
    {
        using var script = new Script(Script.Reply(200, $"[{string.Join(',', Enumerable.Repeat(Row, sent))}]"));
        ActionPlanPage page = await Transferegov.ListActionPlansAsync(new(), null, script.Http);
        Assert.Equal((read, more), (page.Items.Count, page.HasMore));
        Assert.Equal(new ActionPlan(1, "c", 2024, "mo", "s", "cn", "n", "MG", "p", "2023", "cp", 2, "ne", "cf", "a", "b", "i", "1.5", "2", 3), page.Items[0]);
    }

    [Fact]
    public Task A404NamesTheErrorRule() =>
        Refused.NotFoundAsync(Fn, "transferegov.R6", http => Transferegov.ListActionPlansAsync(new(), null, http));
}
