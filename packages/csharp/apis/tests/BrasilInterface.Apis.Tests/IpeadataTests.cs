using System.Net;
using System.Net.Http;
using System.Text;
using BrasilInterface.Apis;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class IpeadataTests
{
    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> respond) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(respond(request));
    }

    [Fact]
    public async Task EncodesQuotesAndPunctuation()
    {
        var seen = new List<string>();
        using var handler = new StubHandler(req =>
        {
            seen.Add(req.RequestUri!.PathAndQuery);
            return new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent("{\"value\":[]}", Encoding.UTF8, "application/json"),
            };
        });
        using var http = new HttpClient(handler);

        Assert.Null(await Ipeadata.GetMetadataAsync("A'B*C", null, http));
        Assert.Empty(await Ipeadata.GetValuesAsync("A'B*C", null, http));
        Assert.Equal(
            [
                "/api/odata4/Metadados('A%27%27B%2AC')",
                "/api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC')",
            ],
            seen);
    }

    [Fact]
    public async Task ExpandsScientificNotationAndRejectsOverflow()
    {
        const string payload =
            "{\"value\":[" +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1979-12-01T00:00:00-02:00\",\"VALVALOR\":7.6183E-09,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-01-01\",\"VALVALOR\":1.23e4,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-02-01\",\"VALVALOR\":-0.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-03-01\",\"VALVALOR\":null,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}" +
            "]}";
        using var handler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent(payload, Encoding.UTF8, "application/json"),
        });
        using var http = new HttpClient(handler);

        var rows = await Ipeadata.GetValuesAsync("S", null, http);
        Assert.Equal(["0.0000000076183", "12300", "0", null], rows.Select(r => r.Value));

        using var badHandler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent(
                "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\",\"VALVALOR\":1e-2147483648,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}",
                Encoding.UTF8,
                "application/json"),
        });
        using var bad = new HttpClient(badHandler);
        var err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync("S", null, bad));
        Assert.Equal(ApiErrorKind.Upstream, err.Kind);
    }
}
