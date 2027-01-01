using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the PNCP client sends, what it refuses to send, and the limits of a reply (pncp.R2 to R9).</summary>
public class PncpRequestTests
{
    private const string List = "pncp.listTenders";
    private const string GetOrgan = "pncp.getOrgan";
    private const string Good = "11.222.333/0001-81";
    private const long Largest = 9_007_199_254_740_991;

    private static readonly TenderQuery GoodQuery = new("2026-12-01", "2026-12-02", 6);

    private static Task BadList(string field, TenderQuery? query, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(List, field, "pncp.R2", http => Pncp.ListTendersAsync(query, null, http), kind);

    private static Task BadCnpj(string? cnpj, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(GetOrgan, "cnpj", "pncp.R5", http => Pncp.GetOrganAsync(cnpj, null, http), kind);

    private static string Tender(long year) =>
        $$"""{"numeroControlePNCP":"C","numeroCompra":"N","anoCompra":{{year}},"processo":"P","orgaoEntidade":{"cnpj":"11222333000181","razaoSocial":"O"},"unidadeOrgao":{"municipioNome":"M","nomeUnidade":"U","ufSigla":"SP"},"modalidadeId":6,"modalidadeNome":"MN","situacaoCompraNome":"S","objetoCompra":"D","valorTotalEstimado":1.50,"dataPublicacaoPncp":"2026-12-01T09:00:00"}""";

    [Fact]
    public async Task ABadTenderQueryNamesItsField()
    {
        await BadList("query", null);
        await BadList("startDate", GoodQuery with { StartDate = null });
        await BadList("startDate", GoodQuery with { StartDate = "20261201" }, ApiErrorKind.InvalidInput);
        await BadList("startDate", GoodQuery with { StartDate = "2026-02-30" }, ApiErrorKind.InvalidInput);
        await BadList("endDate", GoodQuery with { EndDate = null });
        await BadList("endDate", GoodQuery with { EndDate = "2026-02-30" }, ApiErrorKind.InvalidInput);
        await BadList("endDate", GoodQuery with { EndDate = "2026-11-30" });
        await BadList("modality", GoodQuery with { Modality = 0 });
        await BadList("modality", GoodQuery with { Modality = 10000 });
        await BadList("page", GoodQuery with { Page = 0 });
        await BadList("page", GoodQuery with { Page = Largest + 1 });
    }

    [Theory]
    [InlineData(1, 1)]
    [InlineData(9999, Largest)]
    public async Task TheUrlTakesTheFirstAndTheLastModalityAndPage(long modality, long page) =>
        Assert.Equal(
            $"https://pncp.gov.br/api/consulta/v1/contratacoes/publicacao?dataInicial=20261201&dataFinal=20261201&codigoModalidadeContratacao={modality}&pagina={page}&tamanhoPagina=10",
            await Refused.UrlAsync("""{"data":[],"paginasRestantes":0}""", http => Pncp.ListTendersAsync(new("2026-12-01", "2026-12-01", modality, page), null, http)));

    [Fact]
    public async Task ABadCnpjNamesItsField()
    {
        await BadCnpj(null, ApiErrorKind.InvalidInput);
        await BadCnpj("11222333000181\uD800", ApiErrorKind.InvalidInput);
        await BadCnpj(Good.PadRight(257));
        await BadCnpj("1122233300018");
        await BadCnpj("1122233300018A");
    }

    [Fact]
    public async Task ARefusedCnpjNamesTheArgument()
    {
        using var script = new Script(Script.Reply(400, "{}"));
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.GetOrganAsync(Good, null, script.Http));
        Assert.Equal((ApiErrorKind.InvalidInput, GetOrgan, "cnpj", "pncp.R5"), (error.Kind, error.Function, error.Field, error.Rule));
    }

    [Theory]
    [InlineData(1, 2, true)]
    [InlineData(2, 2, false)]
    public async Task OnlyAPageBeforeTheLastHasMore(int page, int total, bool more)
    {
        using var script = new Script(Script.Reply(200, $$"""{"data":[],"numeroPagina":{{page}},"totalPaginas":{{total}}}"""));
        Assert.Equal(more, (await Pncp.ListTendersAsync(GoodQuery, null, script.Http)).HasMore);
    }

    [Fact]
    public async Task ATenderHasEveryFieldOfTheReply()
    {
        using var script = new Script(Script.Reply(200, $$"""{"data":[{{Tender(Largest)}}],"paginasRestantes":1}"""));
        TenderPage page = await Pncp.ListTendersAsync(GoodQuery, null, script.Http);
        Assert.Equal(new Tender("C", "N", Largest, "P", "11222333000181", "O", "U", "M", "SP", 6, "MN", "S", "D", "1.5", "2026-12-01T09:00:00"), Assert.Single(page.Items));
        Assert.True(page.HasMore);
    }

    [Fact]
    public async Task AnOrganHasEveryFieldOfTheReply()
    {
        using var script = new Script(Script.Reply(200, """{"cnpj":"12ABC34501DE35","razaoSocial":"L","nomeFantasia":"T","codigoNaturezaJuridica":"1031","descricaoNaturezaJuridica":"N","esferaId":"M","poderId":"E","situacaoCadastral":"ATIVA","statusAtivo":true,"validado":false}"""));
        Assert.Equal(new Organ("12ABC34501DE35", "L", "T", "1031", "N", "M", "E", "ATIVA", true, false), await Pncp.GetOrganAsync("12.abc.345/01de-35", null, script.Http));
        Assert.Equal(["https://pncp.gov.br/api/pncp/v1/orgaos/12ABC34501DE35"], script.Uris);
    }

    [Fact]
    public Task A404NamesTheErrorRule() =>
        Refused.NotFoundAsync(List, "pncp.R7", http => Pncp.ListTendersAsync(GoodQuery, null, http));
}
