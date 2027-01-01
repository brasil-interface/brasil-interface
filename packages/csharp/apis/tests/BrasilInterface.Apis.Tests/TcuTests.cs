using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>TCU Open Data reads on a scripted transport: non-array replies, dates, and CNPJ filtering.</summary>
public class TcuTests
{
    private const string RulingRow =
        """{"key":"ACORDAO-COMPLETO-0000001","tipo":"ACÓRDÃO","anoAcordao":"2025","titulo":"Acórdão 1/2025","numeroAcordao":"1","numeroAta":null,"colegiado":"Plenário","dataSessao":"01/02/2025","relator":"Relator Exemplo","situacao":"OFICIALIZADO","sumario":null,"urlArquivo":null,"urlArquivoPdf":null,"urlAcordao":null}""";

    [Theory]
    [InlineData("{}")]
    [InlineData("null")]
    public async Task NonArrayRepliesAreUpstream(string body)
    {
        using var rulingsScript = new Script(Script.Reply(200, body));
        BrasilInterfaceApiException rulingsErr = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Tcu.ListRulingsAsync(0, 1, null, rulingsScript.Http));
        Assert.Equal(ApiErrorKind.Upstream, rulingsErr.Kind);

        using var debarredScript = new Script(Script.Reply(200, body));
        BrasilInterfaceApiException debarredErr = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Tcu.ListDebarredCompaniesAsync(null, debarredScript.Http));
        Assert.Equal(ApiErrorKind.Upstream, debarredErr.Kind);
    }

    [Theory]
    [InlineData("2025-02-01")]
    [InlineData("01/02/202")]
    [InlineData("01-02/2025")]
    [InlineData("01/02-2025")]
    [InlineData("31/02/2025")]
    public async Task InvalidBrazilianDatesAreUpstream(string date)
    {
        string body = "[" + RulingRow.Replace("01/02/2025", date, StringComparison.Ordinal) + "]";
        using var script = new Script(Script.Reply(200, body));
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Tcu.ListRulingsAsync(0, 1, null, script.Http));
        Assert.Equal(ApiErrorKind.Upstream, error.Kind);
    }

    [Fact]
    public async Task SkipsNonCnpjRowsMissingOtherKeys()
    {
        using var script = new Script(Script.Reply(200, """[{"tipoRegistro":"CPF"}]"""));
        IReadOnlyList<DebarredCompany> rows = await Tcu.ListDebarredCompaniesAsync(null, script.Http);
        Assert.Empty(rows);
    }

    [Fact]
    public async Task TheUrlTakesTheFirstAndTheLastOffsetAndLimit()
    {
        const string root = "https://dados-abertos.apps.tcu.gov.br/api/acordao/recupera-acordaos";
        Assert.Equal($"{root}?inicio=0&quantidade=1", await Refused.UrlAsync("[]", http => Tcu.ListRulingsAsync(0, 1, null, http)));
        Assert.Equal($"{root}?inicio=9007199254740991&quantidade=100", await Refused.UrlAsync("[]", http => Tcu.ListRulingsAsync(9_007_199_254_740_991, 100, null, http)));
    }

    [Fact]
    public async Task ABadArgumentNamesItsField()
    {
        const string fn = "tcu.listRulings";
        await Refused.ArgumentAsync(fn, "offset", "tcu.R1", http => Tcu.ListRulingsAsync(-1, 1, null, http));
        await Refused.ArgumentAsync(fn, "offset", "tcu.R1", http => Tcu.ListRulingsAsync(9_007_199_254_740_992, 1, null, http));
        await Refused.ArgumentAsync(fn, "limit", "tcu.R2", http => Tcu.ListRulingsAsync(0, 0, null, http));
        await Refused.ArgumentAsync(fn, "limit", "tcu.R2", http => Tcu.ListRulingsAsync(0, 101, null, http));
    }

    [Fact]
    public async Task A404NamesTheErrorRule()
    {
        await Refused.NotFoundAsync("tcu.listRulings", "tcu.R5", http => Tcu.ListRulingsAsync(0, 1, null, http));
        await Refused.NotFoundAsync("tcu.listDebarredCompanies", "tcu.R8", http => Tcu.ListDebarredCompaniesAsync(null, http));
    }
}
