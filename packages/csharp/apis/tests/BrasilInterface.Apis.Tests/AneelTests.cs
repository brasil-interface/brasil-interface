using System;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class AneelTests
{
    private sealed class StubHandler(string body) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
    }

    [Fact]
    public async Task ValidatesInputsBeforeNetwork()
    {
        var ex1 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.ListTariffFlagsAsync(0));
        Assert.Equal(ApiErrorKind.InvalidArgument, ex1.Kind);
        Assert.Equal("page", ex1.Field);

        var ex2 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(null));
        Assert.Equal(ApiErrorKind.InvalidArgument, ex2.Kind);
        Assert.Equal("query", ex2.Field);

        var ex3 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(new AneelDatasetSearchQuery { Query = "   " }));
        Assert.Equal(ApiErrorKind.InvalidArgument, ex3.Kind);

        var ex4 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(new AneelDatasetSearchQuery { Query = new string('x', 257) }));
        Assert.Equal(ApiErrorKind.InvalidArgument, ex4.Kind);

        var ex5 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(new AneelDatasetSearchQuery { Query = "energia", Page = 0 }));
        Assert.Equal(ApiErrorKind.InvalidArgument, ex5.Kind);
        Assert.Equal("page", ex5.Field);

        var ex6 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(new AneelDatasetSearchQuery { Query = "\uD800" }));
        Assert.Equal(ApiErrorKind.InvalidInput, ex6.Kind);

        var ex7 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(new AneelDatasetSearchQuery { Query = null! }));
        Assert.Equal(ApiErrorKind.InvalidInput, ex7.Kind);

        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.ListTariffFlagsAsync(0, CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.ListTariffFlagsAsync(0, null, CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(null, CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.SearchDatasetsAsync(null, null, CancellationToken.None));
    }

    [Fact]
    public async Task HandlesEnvelopeEncodingAndNegativeCounts()
    {
        foreach (string bad in new[] { "[]", "{}", """{"success":true}""", """{"success":true,"result":[]}""", """{"success":true,"result":{"total":null,"records":[]}}""", """{"success":true,"result":{"total":-1,"records":[]}}""" })
        {
            using var handler = new StubHandler(bad);
            using var http = new HttpClient(handler);
            var ex = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Aneel.ListTariffFlagsAsync(1, null, http));
            Assert.Equal(ApiErrorKind.Upstream, ex.Kind);
        }

        using var emptyHandler = new StubHandler("""{"success":true,"result":{"count":0,"results":[]}}""");
        using var emptyHttp = new HttpClient(emptyHandler);
        AneelDatasetPage page = await Aneel.SearchDatasetsAsync(new AneelDatasetSearchQuery { Query = "a-b.c_d~e é" }, null, emptyHttp);
        Assert.Empty(page.Items);
        Assert.False(page.HasMore);
    }
}
