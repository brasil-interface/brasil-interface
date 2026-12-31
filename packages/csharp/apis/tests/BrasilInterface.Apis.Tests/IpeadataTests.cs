using System.Net;
using System.Net.Http;
using System.Text;
using BrasilInterface.Apis;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class IpeadataTests
{
    private const string FullMeta =
        "{\"SERCODIGO\":\"S\",\"SERNOME\":\"Name\",\"SERCOMENTARIO\":null,\"SERATUALIZACAO\":\"2026-01-01T00:00:00Z\"," +
        "\"BASNOME\":\"Macro\",\"FNTSIGLA\":\"IBGE\",\"FNTNOME\":\"IBGE\",\"FNTURL\":\"www.ibge.gov.br\"," +
        "\"PERNOME\":\"Mensal\",\"UNINOME\":\"-\",\"MULNOME\":null,\"SERSTATUS\":\"A\",\"TEMCODIGO\":9,\"PAICODIGO\":\"BRA\",\"SERNUMERICA\":false}";

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> respond) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(respond(request));
    }

    private static async Task AssertUpstream(Func<HttpClient, Task> call, string body)
    {
        using var handler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json"),
        });
        using var http = new HttpClient(handler);
        var err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => call(http)).ConfigureAwait(false);
        Assert.Equal(ApiErrorKind.Upstream, err.Kind);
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

        Assert.Null(await Ipeadata.GetMetadataAsync("A'B*C-._~é", null, http));
        Assert.Empty(await Ipeadata.GetValuesAsync("A'B*C", null, http));
        Assert.Equal(
            [
                "/api/odata4/Metadados('A%27%27B%2AC-._~%C3%A9')",
                "/api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC')",
            ],
            seen);
    }

    [Fact]
    public async Task ExpandsDecimalsAndReadsMetadataAndErrors()
    {
        const string payload =
            "{\"value\":[" +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1979-12-01T00:00:00-02:00\",\"VALVALOR\":7.6183E-09,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-01-01\",\"VALVALOR\":1.23e4,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-02-01\",\"VALVALOR\":-0.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-03-01\",\"VALVALOR\":null,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-04-01\",\"VALVALOR\":64360,\"NIVNOME\":\"E\",\"TERCODIGO\":\"1\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-05-01\",\"VALVALOR\":12.50,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-06-01\",\"VALVALOR\":12.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}," +
            "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-07-01\",\"VALVALOR\":0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}" +
            "]}";
        using var handler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent(payload, Encoding.UTF8, "application/json"),
        });
        using var http = new HttpClient(handler);

        var rows = await Ipeadata.GetValuesAsync("S", null, http);
        Assert.Equal(["0.0000000076183", "12300", "0", null, "64360", "12.5", "12", "0"], rows.Select(r => r.Value));

        using var metaHandler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent("{\"value\":[" + FullMeta + "]}", Encoding.UTF8, "application/json"),
        });
        using var metaHttp = new HttpClient(metaHandler);
        var meta = await Ipeadata.GetMetadataAsync("S", null, metaHttp);
        Assert.NotNull(meta);
        Assert.False(meta!.Numeric);

        using var metaNullHandler = new StubHandler(_ => new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent("{\"value\":[" + FullMeta.Replace("false", "null", StringComparison.Ordinal) + "]}", Encoding.UTF8, "application/json"),
        });
        using var metaNullHttp = new HttpClient(metaNullHandler);
        Assert.Null((await Ipeadata.GetMetadataAsync("S", null, metaNullHttp))!.Numeric);

        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetMetadataAsync(""));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync(new string('x', 257)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetMetadataAsync("\uD800"));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync(null));
    }

    [Fact]
    public async Task CoversPublicOverloadsAndUpstreamShapes()
    {
        using var cts = new CancellationTokenSource();
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetMetadataAsync("", cts.Token));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetMetadataAsync("", null, cts.Token));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync("", cts.Token));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync("", null, cts.Token));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetMetadataAsync("", new ClientOptions()));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync("", new ClientOptions()));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Ipeadata.GetValuesAsync(""));

        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "null");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "[]");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[" + FullMeta + "," + FullMeta + "]}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\"}]}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[" + FullMeta.Replace("false", "\"yes\"", StringComparison.Ordinal) + "]}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[" + FullMeta.Replace("\"TEMCODIGO\":9", "\"TEMCODIGO\":1.5", StringComparison.Ordinal) + "]}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[" + FullMeta.Replace("\"TEMCODIGO\":9", "\"TEMCODIGO\":-2147483649", StringComparison.Ordinal) + "]}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[" + FullMeta.Replace("\"TEMCODIGO\":9", "\"TEMCODIGO\":2147483648", StringComparison.Ordinal) + "]}");
        await AssertUpstream(h => Ipeadata.GetMetadataAsync("S", null, h), "{\"value\":[" + FullMeta.Replace("\"TEMCODIGO\":9", "\"TEMCODIGO\":999999999999999999999999", StringComparison.Ordinal) + "]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"bad\",\"VALVALOR\":1,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-02-30T00:00:00Z\",\"VALVALOR\":1,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\",\"VALVALOR\":\"1\",\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\",\"VALVALOR\":1e-325,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\",\"VALVALOR\":1e325,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\",\"VALVALOR\":1e-2147483648,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
        await AssertUpstream(h => Ipeadata.GetValuesAsync("S", null, h), "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\",\"VALVALOR\":1e2147483648,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    }
}
