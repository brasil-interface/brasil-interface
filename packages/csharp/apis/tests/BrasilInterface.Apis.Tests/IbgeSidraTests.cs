using System.Net;
using System.Net.Http;
using System.Text;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class IbgeSidraTests
{
    private const string Header =
        "{\"NC\":\"Nível Territorial (Código)\",\"NN\":\"Nível Territorial\",\"V\":\"Valor\","
        + "\"D1C\":\"Brasil (Código)\",\"D1N\":\"Brasil\",\"D2C\":\"Variável (Código)\","
        + "\"D2N\":\"Variável\",\"D3C\":\"Ano (Código)\",\"D3N\":\"Ano\"}";

    private static SidraQuery Valid() => new("1612", "1", "all", "214", "2023");

    private static async Task WithStubAsync(HttpStatusCode status, string body, Func<HttpClient, Task> action)
    {
        using var handler = new StubHandler(_ => new HttpResponseMessage(status)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json"),
        });
        using var http = new HttpClient(handler);
        await action(http).ConfigureAwait(false);
    }

    private sealed class StubHandler(Func<HttpRequestMessage, HttpResponseMessage> send) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(send(request));
    }

    [Fact]
    public async Task ValidatesQuery()
    {
        var tooMany = Enumerable.Range(1, 11).Select(i => new SidraClassificationFilter($"{i}", "all")).ToList();
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(null))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(null, CancellationToken.None))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(null, new ClientOptions(), CancellationToken.None))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Table = null! }))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Table = new string('1', 257) }))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Table = "  " }))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Table = "abc" }))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Table = "1612\n0" }))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Classifications = tooMany }))).Kind);
        Assert.Equal(ApiErrorKind.InvalidArgument, (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Classifications = [new SidraClassificationFilter("x", "all")] }))).Kind);
        Assert.Equal("classifications", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid() with { Classifications = [null!] }))).Field);
    }

    [Theory]
    [InlineData("null")]
    [InlineData("{}")]
    [InlineData("[]")]
    [InlineData("[1]")]
    [InlineData("[{}]")]
    [InlineData("[{\"NC\":1,\"V\":\"Valor\"}]")]
    [InlineData("[{\"NC\":\"bad\",\"V\":\"Valor\"}]")]
    [InlineData("[{\"NC\":\"Nível Territorial (Código)\"}]")]
    [InlineData("[{\"NC\":\"Nível Territorial (Código)\",\"V\":1}]")]
    [InlineData("[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"bad\"}]")]
    [InlineData("[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"Valor\",\"D4N\":123}]")]
    [InlineData("[" + Header + ",1]")]
    [InlineData("[" + Header + ",{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"a\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\"}]")]
    [InlineData("[" + Header + ",{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"AB\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\"}]")]
    [InlineData("[" + Header + ",{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"12.50\\n\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\"}]")]
    [InlineData("[" + Header + ",{\"NC\":1,\"NN\":\"B\",\"V\":\"1\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\"}]")]
    [InlineData("[" + Header + ",{\"NC\":\"1\",\"NN\":\"B\",\"MC\":1,\"V\":\"1\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\"}]")]
    public Task RejectsBadUpstreamShapes(string body) =>
        WithStubAsync(HttpStatusCode.OK, body, async http =>
        {
            var ex = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid(), null, http)).ConfigureAwait(false);
            Assert.Equal(ApiErrorKind.Upstream, ex.Kind);
        });

    [Fact]
    public async Task HandlesMultiClassificationsOptionalNullAndStatuses()
    {
        const string multi =
            "[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"Valor\",\"D10N\":\"Dez\",\"D4N\":\"Sexo\",\"D2N\":\"Var\"},"
            + "{\"NC\":\"1\",\"NN\":\"B\",\"MC\":null,\"V\":\"10.00\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\",\"D4C\":\"4\",\"D4N\":\"Homens\",\"D10C\":\"1\",\"D10N\":\"Um\"},"
            + "{\"NC\":\"1\",\"NN\":\"B\",\"MN\":\"\",\"V\":\"20.00\",\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\",\"D4C\":\"4\",\"D4N\":\"Homens\",\"D10C\":\"1\",\"D10N\":\"Um\"}]";
        await WithStubAsync(HttpStatusCode.OK, multi, async http =>
        {
            var rows = await IbgeSidra.QueryAsync(Valid(), null, http).ConfigureAwait(false);
            Assert.Null(rows[0].UnitCode);
            Assert.Null(rows[0].UnitName);
            Assert.Equal(["Sexo", "Dez"], rows[0].Classifications.Select(c => c.Classification).ToArray());
            Assert.Equal("10.00", rows[0].Value);
        });

        await WithStubAsync(HttpStatusCode.BadRequest, "Tabela 999999: Tabela inválida", async http =>
        {
            var e400 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid(), null, http)).ConfigureAwait(false);
            Assert.Equal(ApiErrorKind.InvalidInput, e400.Kind);
            Assert.Equal("ibgeSidra.R6", e400.Rule);
        });

        await WithStubAsync(HttpStatusCode.NotFound, "missing", async http =>
        {
            var e404 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Valid(), null, http)).ConfigureAwait(false);
            Assert.Equal(ApiErrorKind.NotFound, e404.Kind);
        });
    }
}
