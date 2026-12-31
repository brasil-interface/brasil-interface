using System;
using System.Collections.Generic;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class BcbRatesTests
{
    private const string HomeRow = "{\"Mes\":\"Out-2026\",\"Modalidade\":\"Financiamento imobiliário com taxas de mercado - Prefixado\",\"Posicao\":1,\"InstituicaoFinanceira\":\"BANCO EXEMPLO S.A.\",\"TaxaJurosAoMes\":0.95,\"TaxaJurosAoAno\":12.00,\"cnpj8\":\"00000001\",\"anoMes\":\"2026-10\"}";
    private const string DailyRow = "{\"InicioPeriodo\":\"2026-12-01\",\"FimPeriodo\":\"2026-12-07\",\"codigoSegmento\":null,\"Segmento\":\"PESSOA FÍSICA\",\"codigoModalidade\":null,\"Modalidade\":\"Cheque especial - Prefixado\",\"Posicao\":1,\"InstituicaoFinanceira\":\"BANCO EXEMPLO S.A.\",\"TaxaJurosAoMes\":2.5,\"TaxaJurosAoAno\":34.49,\"cnpj8\":\"00000001\"}";

    private sealed class StubHandler(HttpStatusCode status, string body) : HttpMessageHandler
    {
        public string LastUri { get; private set; } = "";

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            LastUri = request.RequestUri?.AbsoluteUri ?? "";
            return Task.FromResult(new HttpResponseMessage(status)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
        }
    }

    private static ClientOptions Options() => new() { BaseUrl = new Uri("https://olinda.example") };

    private static HttpClient ClientFor(HttpMessageHandler handler) => new(handler);

    [Fact]
    public async Task ValidatesHomeLoanAndDailyInputsAsync()
    {
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => BcbRates.ListHomeLoanRatesAsync(null));
        foreach (var q in new[]
        {
            new HomeLoanRatesQuery(null),
            new HomeLoanRatesQuery(new string('x', 257)),
            new HomeLoanRatesQuery("   "),
            new HomeLoanRatesQuery("2026-13"),
            new HomeLoanRatesQuery("2026-10", "   "),
            new HomeLoanRatesQuery("2026-10", null, 0),
            new HomeLoanRatesQuery("2026-10", null, 10_000_001),
            new HomeLoanRatesQuery("2026010"),
            new HomeLoanRatesQuery("abcd-10"),
            new HomeLoanRatesQuery("2026-00"),
            new HomeLoanRatesQuery("2026-01x"),
            new HomeLoanRatesQuery("2a26-10"),
            new HomeLoanRatesQuery("20a6-10"),
            new HomeLoanRatesQuery("202a-10"),
            new HomeLoanRatesQuery("2026-1/"),
            new HomeLoanRatesQuery("2026-1a"),
            new HomeLoanRatesQuery("2026-0:"),
        })
        {
            await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => BcbRates.ListHomeLoanRatesAsync(q));
        }

        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => BcbRates.ListDailyRatesAsync(null));
        foreach (var q in new[]
        {
            new DailyRatesQuery(null),
            new DailyRatesQuery("   "),
            new DailyRatesQuery("2026-02-30"),
            new DailyRatesQuery("2026-12-01", "   "),
            new DailyRatesQuery("2026-12-01", null, "   "),
            new DailyRatesQuery("2026-12-01", null, null, 0),
        })
        {
            await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => BcbRates.ListDailyRatesAsync(q));
        }
    }

    [Fact]
    public async Task ListsHomeLoanDailyAndPeriodsAsync()
    {
        var homeItems = new List<string>();
        for (int i = 0; i < 101; i++)
        {
            homeItems.Add(HomeRow);
        }

        using var homeHandler = new StubHandler(HttpStatusCode.OK, "{\"value\":[" + string.Join(",", homeItems) + "]}");
        using var homeClient = ClientFor(homeHandler);
        HomeLoanRatePage homePage = await BcbRates.ListHomeLoanRatesAsync(
            new HomeLoanRatesQuery("2026-01", "Banco's Test", 2),
            Options(),
            homeClient);
        Assert.True(homePage.HasMore);
        Assert.Equal(100, homePage.Items.Count);
        Assert.Equal("12", homePage.Items[0].RatePerYear);
        Assert.Contains("Banco%27%27s%20Test", homeHandler.LastUri, StringComparison.Ordinal);

        var dailyItems = new List<string>();
        for (int i = 0; i < 101; i++)
        {
            dailyItems.Add(DailyRow);
        }

        using var dailyHandler = new StubHandler(HttpStatusCode.OK, "{\"value\":[" + string.Join(",", dailyItems) + "]}");
        using var dailyClient = ClientFor(dailyHandler);
        DailyRatePage dailyPage = await BcbRates.ListDailyRatesAsync(
            new DailyRatesQuery("2026-12-01", "PESSOA FÍSICA", "Cheque especial - Prefixado", 1),
            Options(),
            dailyClient);
        Assert.True(dailyPage.HasMore);
        Assert.Equal(100, dailyPage.Items.Count);
        Assert.Equal("PESSOA FÍSICA", dailyPage.Items[0].Segment);

        using var periodHandler = new StubHandler(HttpStatusCode.OK, "{\"value\":[{\"inicioPeriodo\":\"2026-12-08\",\"fimPeriodo\":\"2026-12-14\"}]}");
        using var periodClient = ClientFor(periodHandler);
        IReadOnlyList<DailyPeriod> periods = await BcbRates.ListDailyPeriodsAsync(Options(), periodClient);
        Assert.Single(periods);
        Assert.Equal("2026-12-08", periods[0].StartDate);

        using var notFoundHandler = new StubHandler(HttpStatusCode.NotFound, "{}");
        using var notFoundClient = ClientFor(notFoundHandler);
        var err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            BcbRates.ListHomeLoanRatesAsync(new HomeLoanRatesQuery("2026-10"), Options(), notFoundClient));
        Assert.Equal(ApiErrorKind.NotFound, err.Kind);

        using var badHomeHandler = new StubHandler(HttpStatusCode.OK, "{\"value\":[{\"Mes\":\"Out-2026\",\"Modalidade\":\"M\",\"Posicao\":null,\"InstituicaoFinanceira\":\"B\",\"TaxaJurosAoMes\":0.95,\"TaxaJurosAoAno\":12.0,\"cnpj8\":\"00000001\",\"anoMes\":\"2026-10\"}]}");
        using var badHomeClient = ClientFor(badHomeHandler);
        Assert.Equal(ApiErrorKind.Upstream, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            BcbRates.ListHomeLoanRatesAsync(new HomeLoanRatesQuery("2026-10"), Options(), badHomeClient))).Kind);

        using var badDailyHandler = new StubHandler(HttpStatusCode.OK, "{\"value\":[{\"InicioPeriodo\":\"2026-12-01\",\"FimPeriodo\":\"2026-12-07\",\"Segmento\":\"PF\",\"Modalidade\":\"M\",\"Posicao\":null,\"InstituicaoFinanceira\":\"B\",\"TaxaJurosAoMes\":1.0,\"TaxaJurosAoAno\":12.0,\"cnpj8\":\"00000001\"}]}");
        using var badDailyClient = ClientFor(badDailyHandler);
        Assert.Equal(ApiErrorKind.Upstream, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            BcbRates.ListDailyRatesAsync(new DailyRatesQuery("2026-12-01"), Options(), badDailyClient))).Kind);
    }
}
