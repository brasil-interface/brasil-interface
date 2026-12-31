using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>Senado reads on a scripted transport: default hosts, cancellation, and reply shape checks (senado.R1 to R10).</summary>
public class SenadoTests
{
    private const string ListBody = "{\"ListaParlamentarEmExercicio\":{\"Parlamentares\":{\"Parlamentar\":[]}}}";
    private const string SenatorBody = "{\"DetalheParlamentar\":{}}";
    private const string MatterBody = "[]";

    [Fact]
    public async Task EachFunctionWithoutOptionsCallsItsDefaultHost()
    {
        using var script = new Script(
            Script.Reply(200, ListBody),
            Script.Reply(200, SenatorBody),
            Script.Reply(200, MatterBody));
        HttpClient original = Http.Shared;
        Http.Shared = script.Http;
        try
        {
            Assert.Empty(await Senado.ListSenatorsAsync().ConfigureAwait(true));
            Assert.Null(await Senado.GetSenatorAsync(1).ConfigureAwait(true));
            Assert.Null(await Senado.GetMatterAsync(1).ConfigureAwait(true));
        }
        finally
        {
            Http.Shared = original;
        }

        string[] expected =
        [
            "https://legis.senado.leg.br/dadosabertos/senador/lista/atual.json",
            "https://legis.senado.leg.br/dadosabertos/senador/1.json",
            "https://legis.senado.leg.br/dadosabertos/processo?codigoMateria=1",
        ];
        Assert.Equal(expected, script.Uris);
    }

    [Fact]
    public async Task EachFunctionStopsWithCancellationWhenItsTokenIsCancelled()
    {
        using var script = new Script(Enumerable.Range(0, 6).Select(_ => Script.Hang()).ToArray());
        using var cancelled = new CancellationTokenSource();
        await cancelled.CancelAsync().ConfigureAwait(true);
        CancellationToken token = cancelled.Token;
        HttpClient original = Http.Shared;
        Http.Shared = script.Http;
        try
        {
            Func<Task>[] calls =
            [
                () => Senado.ListSenatorsAsync(token),
                () => Senado.ListSenatorsAsync(null, token),
                () => Senado.GetSenatorAsync(1, token),
                () => Senado.GetSenatorAsync(1, null, token),
                () => Senado.GetMatterAsync(1, token),
                () => Senado.GetMatterAsync(1, null, token),
            ];
            foreach (Func<Task> call in calls)
            {
                await Assert.ThrowsAnyAsync<OperationCanceledException>(call).ConfigureAwait(true);
            }
        }
        finally
        {
            Http.Shared = original;
        }
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("null")]
    [InlineData("[]")]
    [InlineData("{}")]
    [InlineData("{\"ListaParlamentarEmExercicio\":5}")]
    [InlineData("{\"ListaParlamentarEmExercicio\":{\"Parlamentares\":{\"Parlamentar\":[{\"IdentificacaoParlamentar\":{}}]}}}")]
    [InlineData("{\"ListaParlamentarEmExercicio\":{\"Parlamentares\":{\"Parlamentar\":[{\"IdentificacaoParlamentar\":{\"CodigoParlamentar\":1}}]}}}")]
    [InlineData("{\"ListaParlamentarEmExercicio\":{\"Parlamentares\":{\"Parlamentar\":[{\"IdentificacaoParlamentar\":{\"CodigoParlamentar\":\"1\",\"NomeParlamentar\":\"A\",\"NomeCompletoParlamentar\":\"B\",\"SexoParlamentar\":\"F\",\"UfParlamentar\":\"SP\",\"EmailParlamentar\":123}}]}}}")]
    public async Task ListSenatorsRejectsMalformedRepliesAsUpstream(string body)
    {
        using var script = new Script(Script.Reply(200, body));
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Senado.ListSenatorsAsync(null, script.Http)).ConfigureAwait(true);
        Assert.Equal(ApiErrorKind.Upstream, error.Kind);
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("{}")]
    [InlineData("[123]")]
    [InlineData("[{\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"}]")]
    [InlineData("[{\"id\":\"8542078\",\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"}]")]
    [InlineData("[{\"id\":1.5,\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"}]")]
    [InlineData("[{\"id\":0,\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"}]")]
    [InlineData("[{\"id\":9007199254740992,\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"}]")]
    [InlineData("[{\"id\":8542078,\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"},{\"id\":8542079}]")]
    public async Task GetMatterRejectsMalformedRepliesAsUpstream(string body)
    {
        using var script = new Script(Script.Reply(200, body));
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
            () => Senado.GetMatterAsync(160000, null, script.Http)).ConfigureAwait(true);
        Assert.Equal(ApiErrorKind.Upstream, error.Kind);
    }

    [Fact]
    public async Task GetMatterAcceptsMinimalRows()
    {
        const string active = "[{\"id\":8542078,\"codigoMateria\":160000,\"identificacao\":\"PL 1/2026\",\"tramitando\":\"Sim\"}]";
        const string closed = "[{\"id\":8145618,\"codigoMateria\":150000,\"identificacao\":\"RQN 42/2021\",\"tramitando\":\"Não\",\"situacaoAtual\":null,\"urlDocumento\":null}]";
        using var script = new Script(Script.Reply(200, active), Script.Reply(200, closed));
        Matter? first = await Senado.GetMatterAsync(160000, null, script.Http).ConfigureAwait(true);
        Matter? second = await Senado.GetMatterAsync(150000, null, script.Http).ConfigureAwait(true);
        Assert.NotNull(first);
        Assert.True(first.InProgress);
        Assert.Null(first.DocumentType);
        Assert.Null(first.Summary);
        Assert.Null(first.Author);
        Assert.Null(first.PresentedOn);
        Assert.Null(first.CurrentStatus);
        Assert.Null(first.Document);
        Assert.NotNull(second);
        Assert.False(second.InProgress);
        Assert.Null(second.Document);
    }
}
