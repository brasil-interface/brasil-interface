using System.Net;
using System.Net.Http;
using System.Text;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class BndesTests
{
    private sealed class StubHandler(Func<HttpResponseMessage> respond) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(respond());
    }

    private sealed class StubClient : IDisposable
    {
        private readonly StubHandler _handler;
        internal HttpClient Client { get; }

        internal StubClient(HttpStatusCode status, string body)
        {
            _handler = new StubHandler(() => new HttpResponseMessage(status)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
            Client = new HttpClient(_handler, disposeHandler: true);
        }

        public void Dispose()
        {
            Client.Dispose();
            _handler.Dispose();
        }
    }

    private static StubClient Client(HttpStatusCode status, string body) => new(status, body);

    [Fact]
    public async Task SearchAndGetAndErrors()
    {
        var opts = new ClientOptions { BaseUrl = new Uri("https://example.test") };
        using var searchHttp = Client(
            HttpStatusCode.OK,
            """{"success":true,"result":{"count":21,"results":[{"id":"1","name":"n","title":"t","notes":null,"url":"","organization":null,"metadata_modified":null,"num_resources":0}]}}""");
        var page = await Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a b"), opts, searchHttp.Client);
        Assert.True(page.HasMore);
        Assert.Null(page.Items[0].Link);

        using var notFoundHttp = Client(HttpStatusCode.NotFound, "{}");
        var nf = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, notFoundHttp.Client));
        Assert.Equal(ApiErrorKind.NotFound, nf.Kind);
        Assert.Null(await Bndes.GetDatasetAsync("missing", opts, notFoundHttp.Client));

        using var dsHttp = Client(
            HttpStatusCode.OK,
            """{"success":true,"result":{"id":"1","name":"n","title":"t","notes":"d","url":"https://x","organization":{"title":"BNDES"},"license_title":"ODbL","metadata_modified":"2026-01-01","tags":[{"name":"tag"}],"resources":[{"id":"r1","name":"CSV","format":"CSV","url":"","description":null,"size":null,"last_modified":null}]}}""");
        var ds = await Bndes.GetDatasetAsync("n", opts, dsHttp.Client);
        Assert.NotNull(ds);
        Assert.Equal("BNDES", ds.Organization);
        Assert.Null(ds.Resources[0].ResourceLink);

        foreach (string bad in new[] { "[]", """{"success":false,"result":{}}""", """{"success":true,"result":[]}""" })
        {
            using var badHttp = Client(HttpStatusCode.OK, bad);
            var err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, badHttp.Client));
            Assert.Equal(ApiErrorKind.Upstream, err.Kind);
        }

        using var badSizeHttp = Client(
            HttpStatusCode.OK,
            """{"success":true,"result":{"count":1,"results":[{"id":"1","name":"n","title":"t","notes":null,"url":null,"organization":{"title":"BNDES"},"metadata_modified":"2026-01-01","num_resources":null}]}}""");
        Assert.Equal(
            ApiErrorKind.Upstream,
            (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a~-._é"), opts, badSizeHttp.Client))).Kind);

        using var badJsonHttp = Client(HttpStatusCode.OK, "not json");
        Assert.Equal(
            ApiErrorKind.Upstream,
            (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, badJsonHttp.Client))).Kind);

        using var badNoResultHttp = Client(HttpStatusCode.OK, """{"success":true}""");
        Assert.Equal(
            ApiErrorKind.Upstream,
            (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, badNoResultHttp.Client))).Kind);

        using var badEnvHttp = Client(HttpStatusCode.OK, """{"success":true,"result":[]}""");
        Assert.Equal(
            ApiErrorKind.Upstream,
            (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, badEnvHttp.Client))).Kind);

        using var badSuccessHttp = Client(HttpStatusCode.OK, """{"no_success":true}""");
        Assert.Equal(
            ApiErrorKind.Upstream,
            (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, badSuccessHttp.Client))).Kind);

        using var badRootHttp = Client(HttpStatusCode.OK, "null");
        Assert.Equal(
            ApiErrorKind.Upstream,
            (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
                Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a"), opts, badRootHttp.Client))).Kind);

        // Exercise public overloads without reaching the network (validation fails before HTTP).
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("")));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery(""), CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery(""), opts, CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.GetDatasetAsync(""));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.GetDatasetAsync("", CancellationToken.None));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.GetDatasetAsync("", opts, CancellationToken.None));

        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(null, opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery(""), opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("   "), opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a", 0), opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a", 450359962737050), opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.SearchDatasetsAsync(new BndesDatasetSearchQuery("a\uD800"), opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.GetDatasetAsync(null, opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.GetDatasetAsync("a\uD800", opts, searchHttp.Client));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Bndes.GetDatasetAsync(new string('x', 257), opts, searchHttp.Client));
    }
}
