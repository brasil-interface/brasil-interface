using System.Net;
using System.Net.Http;
using System.Text;
using Xunit;

namespace BrasilInterface.Apis.Tests;

public sealed class TransferegovTests
{
    private const string GoodRow =
        """{"id_plano_acao":1,"codigo_plano_acao":"c","ano_plano_acao":2024,"modalidade_plano_acao":"Especial","situacao_plano_acao":"CIENTE","cnpj_beneficiario_plano_acao":"11222333000181","nome_beneficiario_plano_acao":"N","uf_beneficiario_plano_acao":"MG","nome_parlamentar_emenda_plano_acao":"P","ano_emenda_parlamentar_plano_acao":"2024","codigo_parlamentar_emenda_plano_acao":"1","sequencial_emenda_parlamentar_plano_acao":1,"numero_emenda_parlamentar_plano_acao":"1","codigo_emenda_parlamentar_formatado_plano_acao":"1","codigo_descricao_areas_politicas_publicas_plano_acao":null,"descricao_programacao_orcamentaria_plano_acao":null,"motivo_impedimento_plano_acao":null,"valor_custeio_plano_acao":0,"valor_investimento_plano_acao":0,"id_programa":1}""";

    [Fact]
    public async Task OverloadsAndLoneSurrogateThrowApiException()
    {
        var query = new ActionPlanQuery(Year: 2019);
        var e1 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(query));
        var e2 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(query, CancellationToken.None));
        var e3 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(query, null, CancellationToken.None));
        var e4 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(new ActionPlanQuery(BeneficiaryCnpj: "12\uD80034")));
        var e5 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(new ActionPlanQuery(BeneficiaryCnpj: "12!34567890123")));
        var e6 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(new ActionPlanQuery(BeneficiaryCnpj: "12:34567890123")));
        var e7 = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Transferegov.ListActionPlansAsync(new ActionPlanQuery(BeneficiaryCnpj: "1122233300018A")));
        Assert.All([e1, e2, e3, e4, e5, e6, e7], e => Assert.Equal(ApiErrorKind.InvalidArgument, e.Kind));
    }

    [Theory]
    [InlineData("id_plano_acao")]
    [InlineData("ano_plano_acao")]
    [InlineData("sequencial_emenda_parlamentar_plano_acao")]
    [InlineData("id_programa")]
    public async Task NullCountFieldIsUpstream(string field)
    {
        string body = "[" + GoodRow.Replace($"\"{field}\":{(field == "ano_plano_acao" ? "2024" : "1")}", $"\"{field}\":null", StringComparison.Ordinal) + "]";
        using var handler = new FakeHandler(body);
        using var http = new HttpClient(handler);
        var err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Transferegov.ListActionPlansAsync(new ActionPlanQuery(), new ClientOptions { BaseUrl = new Uri("https://example.test") }, http));
        Assert.Equal(ApiErrorKind.Upstream, err.Kind);
    }

    private sealed class FakeHandler(string body) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
            Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK)
            {
                Content = new StringContent(body, Encoding.UTF8, "application/json"),
            });
    }
}
