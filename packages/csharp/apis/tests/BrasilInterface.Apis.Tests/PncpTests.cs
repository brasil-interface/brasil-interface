using System.Net;
using System.Net.Http;
using System.Text;
using BrasilInterface.Apis;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class PncpTests
{
    private const string SampleTender = """
        {
          "numeroControlePNCP": "11222333000181-1-000001/2026",
          "numeroCompra": "PE-001",
          "anoCompra": 2026,
          "processo": "PROC-001/2026",
          "situacaoCompraNome": "Divulgada no PNCP",
          "orgaoEntidade": {"cnpj": "11222333000181", "razaoSocial": "PREFEITURA EXEMPLO"},
          "unidadeOrgao": {"municipioNome": "Vila Exemplo", "nomeUnidade": "SECRETARIA EXEMPLO", "ufSigla": "SP"},
          "modalidadeId": 6,
          "modalidadeNome": "Pregão - Eletrônico",
          "objetoCompra": "Material.",
          "valorTotalEstimado": 125.50,
          "dataPublicacaoPncp": "2026-12-01T09:00:00"
        }
        """;

    private sealed class StubHandler(HttpStatusCode status, string body) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(status)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
    }

    [Fact]
    public async Task ListTendersValidatesInputs()
    {
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(null));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery(null, "2026-12-02", 6)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("bad", "2026-12-02", 6)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("2026-02-30", "2026-03-01", 6)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("2026-12-05", "2026-12-01", 6)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("2026-12-01", "2026-12-02", 0)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("2026-12-01", "2026-12-02", 6, 0)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("2026-12-01", "2026-12-02", 10000)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(new TenderQuery("2026-12-01", "2026-12-02", 6, 9_007_199_254_740_992)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(null, CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.ListTendersAsync(null, null, CancellationToken.None));
    }

    [Fact]
    public async Task ListTendersHandlesRepliesAndErrors()
    {
        var query = new TenderQuery("2026-12-01", "2026-12-02", 6);
        using var h204 = new StubHandler(HttpStatusCode.NoContent, "");
        using var c204 = new HttpClient(h204, disposeHandler: false);
        TenderPage empty = await Pncp.ListTendersAsync(query, null, c204);
        Assert.Empty(empty.Items);
        Assert.False(empty.HasMore);

        string body = "{\"data\":[" + SampleTender + "],\"numeroPagina\":1,\"totalPaginas\":2}";
        using var h200 = new StubHandler(HttpStatusCode.OK, body);
        using var c200 = new HttpClient(h200, disposeHandler: false);
        TenderPage page = await Pncp.ListTendersAsync(query, null, c200);
        Assert.True(page.HasMore);
        Assert.Equal("125.5", page.Items[0].EstimatedTotal);

        using var h404 = new StubHandler(HttpStatusCode.NotFound, "{}");
        using var c404 = new HttpClient(h404, disposeHandler: false);
        var ex404 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Pncp.ListTendersAsync(query, null, c404));
        Assert.Equal(ApiErrorKind.NotFound, ex404.Kind);

        string[] badBodies =
        [
            "{\"data\":[" + SampleTender + "]}",
            "{\"data\":[\"bad\"],\"paginasRestantes\":0}",
            "{\"data\":[" + SampleTender.Replace("\"anoCompra\": 2026", "\"anoCompra\": \"bad\"", StringComparison.Ordinal) + "],\"paginasRestantes\":0}",
            "{\"data\":[" + SampleTender.Replace("\"anoCompra\": 2026", "\"anoCompra\": 9007199254740993", StringComparison.Ordinal) + "],\"paginasRestantes\":0}",
            "{\"data\":[" + SampleTender.Replace("\"anoCompra\": 2026", "\"anoCompra\": 99999999999999999999", StringComparison.Ordinal) + "],\"paginasRestantes\":0}",
            "{\"data\":[" + SampleTender.Replace("\"anoCompra\": 2026", "\"anoCompra\": 1.5", StringComparison.Ordinal) + "],\"paginasRestantes\":0}",
            "{\"data\":[" + SampleTender.Replace("\"anoCompra\": 2026,", "", StringComparison.Ordinal) + "],\"paginasRestantes\":0}",
            "{\"data\":[" + SampleTender + "],\"paginasRestantes\":1e20}",
        ];
        foreach (string badBody in badBodies)
        {
            using var hBad = new StubHandler(HttpStatusCode.OK, badBody);
            using var cBad = new HttpClient(hBad, disposeHandler: false);
            var bad = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
                () => Pncp.ListTendersAsync(query, null, cBad));
            Assert.Equal(ApiErrorKind.Upstream, bad.Kind);
        }
    }

    [Fact]
    public async Task GetOrganValidatesAndParses()
    {
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.GetOrganAsync(new string('1', 257)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.GetOrganAsync(null));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.GetOrganAsync("123"));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.GetOrganAsync("123", CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Pncp.GetOrganAsync("123", null, CancellationToken.None));

        using var h404 = new StubHandler(HttpStatusCode.NotFound, "{}");
        using var c404 = new HttpClient(h404, disposeHandler: false);
        Assert.Null(await Pncp.GetOrganAsync("11444777000161", null, c404));

        using var h400 = new StubHandler(HttpStatusCode.BadRequest, "{}");
        using var c400 = new HttpClient(h400, disposeHandler: false);
        var bad400 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Pncp.GetOrganAsync("00000000000000", null, c400));
        Assert.Equal(ApiErrorKind.InvalidInput, bad400.Kind);

        string[] badBodies =
        [
            "not-json",
            "[]",
            "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\",\"statusAtivo\":\"yes\",\"validado\":true}",
            "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\",\"validado\":true}",
            "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\",\"statusAtivo\":true}",
        ];
        foreach (string badBody in badBodies)
        {
            using var hBad = new StubHandler(HttpStatusCode.OK, badBody);
            using var cBad = new HttpClient(hBad, disposeHandler: false);
            var bad = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
                () => Pncp.GetOrganAsync("11222333000181", null, cBad));
            Assert.Equal(ApiErrorKind.Upstream, bad.Kind);
        }

        using var h200 = new StubHandler(
            HttpStatusCode.OK,
            "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\",\"statusAtivo\":true,\"validado\":false}");
        using var c200 = new HttpClient(h200, disposeHandler: false);
        Organ? organ = await Pncp.GetOrganAsync(" 11.222.333/0001-81 ", null, c200);
        Assert.NotNull(organ);
        Assert.True(organ.Active);
        Assert.False(organ.Validated);
    }
}
