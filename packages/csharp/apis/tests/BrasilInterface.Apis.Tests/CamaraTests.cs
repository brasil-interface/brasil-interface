using System.Text.RegularExpressions;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>Camara API reads on a scripted transport: all overloads, nullables, and shape errors.</summary>
public class CamaraTests
{
    private const string DeputyStatus = "{\"nome\":\"Albuquerque\",\"siglaPartido\":\"REPUBLICANOS\",\"siglaUf\":\"RR\","
        + "\"idLegislatura\":57,\"situacao\":\"Exercício\",\"email\":\"dep@camara.leg.br\",\"urlFoto\":null,\"gabinete\":null}";
    private const string DeputyBody = "{\"dados\":{\"id\":220538,\"nomeCivil\":\"Nome\",\"ultimoStatus\":" + DeputyStatus
        + ",\"escolaridade\":null,\"ufNascimento\":null,\"municipioNascimento\":null,\"urlWebsite\":null}}";
    private const string BillBody = "{\"dados\":{\"id\":2196833,\"siglaTipo\":\"PEC\",\"codTipo\":136,\"numero\":45,\"ano\":2019,"
        + "\"ementa\":\"Ementa\",\"dataApresentacao\":null,\"descricaoTipo\":null,\"ementaDetalhada\":null,"
        + "\"keywords\":null,\"statusProposicao\":null,\"urlInteiroTeor\":null}}";

    [Fact]
    public async Task AllPublicOverloadsCallTheCamaraDefaultHost()
    {
        using var script = new Script(
            Script.Reply(200, "{\"dados\":[]}"),
            Script.Reply(200, DeputyBody),
            Script.Reply(200, "{\"dados\":[],\"links\":[]}"),
            Script.Reply(200, BillBody));
        HttpClient original = Http.Shared;
        Http.Shared = script.Http;
        try
        {
            Assert.Empty(await Camara.ListDeputiesAsync("RR").ConfigureAwait(true));
            Deputy? dep = await Camara.GetDeputyAsync(220538).ConfigureAwait(true);
            Assert.Equal("dep@camara.leg.br", dep?.Email);
            Assert.Empty((await Camara.ListBillsAsync("PEC", 2023, 1).ConfigureAwait(true)).Items);
            Bill? bill = await Camara.GetBillAsync(2196833).ConfigureAwait(true);
            Assert.Null(bill?.Status);
            Assert.Null(bill?.StatusBody);
        }
        finally
        {
            Http.Shared = original;
        }
        Assert.All(script.Uris, u => Assert.StartsWith("https://dadosabertos.camara.leg.br/api/v2/", u, StringComparison.Ordinal));
    }

    [Fact]
    public async Task AllPublicOverloadsStopWhenTokenIsCancelled()
    {
        using var script = new Script(Enumerable.Range(0, 8).Select(_ => Script.Hang()).ToArray());
        using var cancelled = new CancellationTokenSource();
        await cancelled.CancelAsync().ConfigureAwait(true);
        CancellationToken token = cancelled.Token;
        HttpClient original = Http.Shared;
        Http.Shared = script.Http;
        try
        {
            Func<Task>[] calls =
            [
                () => Camara.ListDeputiesAsync("RR", token),
                () => Camara.ListDeputiesAsync("RR", null, token),
                () => Camara.GetDeputyAsync(220538, token),
                () => Camara.GetDeputyAsync(220538, null, token),
                () => Camara.ListBillsAsync("PEC", 2023, 1, token),
                () => Camara.ListBillsAsync("PEC", 2023, 1, null, token),
                () => Camara.GetBillAsync(2196833, token),
                () => Camara.GetBillAsync(2196833, null, token),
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

    [Fact]
    public async Task BillTypeValidationAndReqIntBoundsAreEnforced()
    {
        using var script = new Script();
        string loneSurrogate = "PL" + (char)0xD800;
        foreach (string? bad in new[] { null, loneSurrogate })
        {
            BrasilInterfaceApiException err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
                () => Camara.ListBillsAsync(bad, 2023, 1, null, script.Http)).ConfigureAwait(true);
            Assert.Equal((ApiErrorKind.InvalidInput, "billType"), (err.Kind, err.Field));
        }

        string[] badBodies =
        [
            "{\"dados\":[{\"id\":null,\"siglaTipo\":\"PEC\",\"codTipo\":136,\"numero\":45,\"ano\":2019,\"ementa\":\"x\",\"dataApresentacao\":null}]}",
            "{\"dados\":[{\"id\":0,\"siglaTipo\":\"PEC\",\"codTipo\":136,\"numero\":45,\"ano\":2019,\"ementa\":\"x\",\"dataApresentacao\":null}]}",
            "{\"dados\":[{\"id\":9007199254740992,\"siglaTipo\":\"PEC\",\"codTipo\":136,\"numero\":45,\"ano\":2019,\"ementa\":\"x\",\"dataApresentacao\":null}]}",
        ];
        foreach (string body in badBodies)
        {
            using var badScript = new Script(Script.Reply(200, body));
            BrasilInterfaceApiException err = await Assert.ThrowsAsync<BrasilInterfaceApiException>(
                () => Camara.ListBillsAsync("PEC", 2023, 1, null, badScript.Http)).ConfigureAwait(true);
            Assert.Equal(ApiErrorKind.Upstream, err.Kind);
        }
    }

    [Fact]
    public async Task DeputyWithNullEmailAndCabinetObjectReadsCabinetEmail()
    {
        string body = Regex.Replace(
            DeputyBody,
            "\"email\":\"dep@camara.leg.br\",\"urlFoto\":null,\"gabinete\":null",
            "\"email\":null,\"urlFoto\":null,\"gabinete\":{\"email\":\"gab@camara.leg.br\"}");
        using var script = new Script(Script.Reply(200, body));
        Deputy? dep = await Camara.GetDeputyAsync(220538, null, script.Http).ConfigureAwait(true);
        Assert.Equal("gab@camara.leg.br", dep?.Email);

        string bothNull = DeputyBody.Replace("\"email\":\"dep@camara.leg.br\"", "\"email\":null", StringComparison.Ordinal);
        using var nullScript = new Script(Script.Reply(200, bothNull));
        Deputy? noEmail = await Camara.GetDeputyAsync(220538, null, nullScript.Http).ConfigureAwait(true);
        Assert.Null(noEmail?.Email);
    }
}
