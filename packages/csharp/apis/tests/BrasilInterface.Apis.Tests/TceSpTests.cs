using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Threading;
using System.Threading.Tasks;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public class TceSpTests
{
    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> respond) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(respond(request));
    }

    [Fact]
    public async Task ListsMunicipalitiesSortedBySlug()
    {
        using var handler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent("""[{"municipio":"vila-verde","municipio_extenso":"Vila Verde"},{"municipio":"aguas-de-teste","municipio_extenso":"Águas de Teste"}]"""),
        });
        using var http = new HttpClient(handler);
        IReadOnlyList<TceSpMunicipality> rows = await TceSp.ListMunicipalitiesAsync(new ClientOptions { BaseUrl = new Uri("https://example.test") }, http);
        Assert.Equal(["aguas-de-teste", "vila-verde"], [rows[0].Slug, rows[1].Slug]);
    }

    [Fact]
    public async Task ListsRevenuesPreservingVerbatimAmounts()
    {
        using var handler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent("""[{"orgao":"PREF","mes":"Janeiro","ds_fonte_recurso":"01","ds_cd_aplicacao_fixo":"110","ds_alinea":"Taxa &quot;X&quot;","ds_subalinea":"","vl_arrecadacao":"3.792,38"}]"""),
        });
        using var http = new HttpClient(handler);
        IReadOnlyList<Revenue> rows = await TceSp.ListRevenuesAsync(
            new RevenueQuery("  MUNICIPIO-ALFA-01 ", 2024, 1),
            new ClientOptions { BaseUrl = new Uri("https://example.test") },
            http);
        Assert.Single(rows);
        Assert.Equal("3.792,38", rows[0].Amount);
        Assert.Equal("Taxa &quot;X&quot;", rows[0].Heading);
    }

    [Fact]
    public async Task ValidatesQueriesBeforeRequest()
    {
        var cases = new (RevenueQuery? Query, string Field)[]
        {
            (null, "query"),
            (new RevenueQuery(null, 2024, 1), "municipality"),
            (new RevenueQuery(new string('a', 257), 2024, 1), "municipality"),
            (new RevenueQuery("", 2024, 1), "municipality"),
            (new RevenueQuery("-alfa", 2024, 1), "municipality"),
            (new RevenueQuery("alfa-", 2024, 1), "municipality"),
            (new RevenueQuery("alfa--beta", 2024, 1), "municipality"),
            (new RevenueQuery("alfa_beta", 2024, 1), "municipality"),
            (new RevenueQuery("alfa{beta", 2024, 1), "municipality"),
            (new RevenueQuery("../admin", 2024, 1), "municipality"),
            (new RevenueQuery("alfa", 2013, 1), "year"),
            (new RevenueQuery("alfa", 2101, 1), "year"),
            (new RevenueQuery("alfa", 2024, 0), "month"),
            (new RevenueQuery("alfa", 2024, 13), "month"),
        };
        foreach ((RevenueQuery? query, string field) in cases)
        {
            BrasilInterfaceApiException ex = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => TceSp.ListRevenuesAsync(query));
            Assert.Equal(ApiErrorKind.InvalidArgument, ex.Kind);
            Assert.Equal(field, ex.Field);
            Assert.Equal("tceSp.R2", ex.Rule);
        }
    }

    [Theory]
    [InlineData("AZaz09-Z9", 2014, 1, "azaz09-z9/2014/1")]
    [InlineData("a", 2100, 12, "a/2100/12")]
    public async Task TheUrlTakesTheFirstAndTheLastYearAndMonth(string municipality, long year, long month, string path) =>
        Assert.Equal(
            $"https://transparencia.tce.sp.gov.br/api/json/receitas/{path}",
            await Refused.UrlAsync("[]", http => TceSp.ListRevenuesAsync(new RevenueQuery(municipality, year, month), null, http)));

    [Fact]
    public async Task AMunicipalityHasAtMost256CodePointsBeforeItIsTrimmed()
    {
        Assert.EndsWith("/receitas/a/2024/1", await Refused.UrlAsync("[]", http => TceSp.ListRevenuesAsync(new RevenueQuery("a".PadRight(256), 2024, 1), null, http)), StringComparison.Ordinal);
        await Refused.ArgumentAsync("tceSp.listRevenues", "municipality", "tceSp.R2", http => TceSp.ListRevenuesAsync(new RevenueQuery("a".PadRight(257), 2024, 1), null, http));
    }
}
