using System.Net;
using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>SICONFI validation, options, pagination and shape tests.</summary>
public class SiconfiTests
{
    [Fact]
    public async Task ValidationAndOptionErrorsFailBeforeAnyRequest()
    {
        using var script = new Script();
        Assert.Equal("siconfi.R4", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(2024, 1, 35, new Siconfi.GetRreoOptions { StatementType = (StatementType)99 }, script.Http))).Rule);
        Assert.Equal("siconfi.R7", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(2024, 1, 35, new Siconfi.GetRreoOptions { Annex = new string('a', 257) }, script.Http))).Rule);
        Assert.Equal("siconfi.R7", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(2024, 1, 35, new Siconfi.GetRreoOptions { Annex = "a\uD800" }, script.Http))).Rule);
        Assert.Equal("siconfi.R7", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(2024, 1, 35, new Siconfi.GetRreoOptions { Annex = "   " }, script.Http))).Rule);
        Assert.Equal("siconfi.R4", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(0, 1, 35, null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 1, 35, "E", new Siconfi.GetRgfOptions { Periodicity = (Periodicity)99 }, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 1, 35, "E", new Siconfi.GetRgfOptions { StatementType = (StatementType)99 }, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 1, 35, new string('E', 257), null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 1, 35, null, null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 1, 35, "E\uD800", null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 1, 35, "EE", null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(2024, 3, 35, "E", new Siconfi.GetRgfOptions { Periodicity = Periodicity.Semestral }, script.Http))).Rule);
        Assert.Equal("siconfi.R6", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetDcaAsync(0, 35, null, script.Http))).Rule);
        Assert.Empty(script.Uris);
    }

    [Fact]
    public async Task PaginationAnnexAndShapeErrorsAreEnforced()
    {
        using var nonObj = new Script(Script.Reply(200, "[]"));
        Assert.Equal("siconfi.R2", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, nonObj.Http))).Rule);

        using var badMore = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":\"yes\"}"));
        Assert.Equal("siconfi.R2", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, badMore.Http))).Rule);

        using var emptyMore = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":true}"));
        Assert.Equal("siconfi.R2", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, emptyMore.Http))).Rule);

        using var tooMany = new Script(Enumerable.Repeat(Script.Reply(200, "{\"items\":[{}],\"hasMore\":true}"), 21).ToArray());
        Assert.Equal("siconfi.R2", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, tooMany.Http))).Rule);

        using var badCap = new Script(Script.Reply(200,
            "{\"items\":[{\"cod_ibge\":1,\"ente\":\"U\",\"capital\":\"9\",\"regiao\":\"BR\",\"uf\":null,\"esfera\":\"U\",\"exercicio\":2024,\"populacao\":1,\"cnpj\":\"00000000000100\"}],\"hasMore\":false}"));
        Assert.Equal("siconfi.R3", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, badCap.Http))).Rule);

        using var missingItems = new Script(Script.Reply(200, "{\"hasMore\":false}"));
        Assert.Equal("siconfi.R2", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, missingItems.Http))).Rule);

        using var badCount = new Script(Script.Reply(200,
            "{\"items\":[{\"cod_ibge\":null,\"ente\":\"U\",\"capital\":\"0\",\"regiao\":\"BR\",\"uf\":null,\"esfera\":\"U\",\"exercicio\":2024,\"populacao\":1,\"cnpj\":\"00000000000100\"}],\"hasMore\":false}"));
        Assert.Equal("C-ERR-2", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.ListEntitiesAsync(null, badCount.Http))).Rule);

        using var rreo = new Script(Script.Reply(200,
            "{\"items\":[{\"exercicio\":2024,\"demonstrativo\":\"RREO Simplificado\",\"periodo\":1,\"periodicidade\":\"B\",\"instituicao\":\"SP\",\"cod_ibge\":35,\"uf\":\"SP\",\"populacao\":1,\"anexo\":\"RREO-Anexo 01\",\"esfera\":\"E\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":10}],\"hasMore\":false}"));
        var rreoRows = await Siconfi.GetRreoAsync(2024, 1, 35, new Siconfi.GetRreoOptions { StatementType = StatementType.Simplified, Annex = "RREO-Anexo 01 é" }, rreo.Http);
        Assert.Single(rreoRows);

        using var rgf = new Script(
            Script.Reply(200, "{\"items\":[{\"exercicio\":2024,\"periodo\":1,\"periodicidade\":\"S\",\"instituicao\":\"C\",\"cod_ibge\":4305371,\"uf\":\"RS\",\"co_poder\":\"E\",\"populacao\":1,\"anexo\":\"RGF-Anexo 01\",\"esfera\":\"M\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":-1.5}],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        var rgfRows = await Siconfi.GetRgfAsync(2024, 1, 4305371, "e", new Siconfi.GetRgfOptions { Periodicity = Periodicity.Semestral, StatementType = StatementType.Simplified, Annex = "RGF-Anexo 01._~" }, rgf.Http);
        Assert.Single(rgfRows);
        foreach (string pw in new[] { "L", "J", "M", "D" })
        {
            Assert.Empty(await Siconfi.GetRgfAsync(2024, 1, 35, pw, null, rgf.Http));
        }

        using var dca = new Script(Script.Reply(200,
            "{\"items\":[{\"exercicio\":2023,\"instituicao\":\"SP\",\"cod_ibge\":35,\"uf\":\"SP\",\"anexo\":\"DCA-Anexo I-AB\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":0,\"populacao\":1}],\"hasMore\":false}"));
        var dcaRows = await Siconfi.GetDcaAsync(2023, 35, new Siconfi.GetDcaOptions { Annex = "DCA-Anexo I-AB!" }, dca.Http);
        Assert.Single(dcaRows);
        Assert.Contains("no_anexo=DCA-Anexo%20I-AB%21", dca.Uris[0], StringComparison.Ordinal);

        // Exercise zero-arg / default-arg overloads (invalid local args so zero network).
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.GetRreoAsync(0, 1, 35));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.GetRgfAsync(0, 1, 35, "E"));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.GetDcaAsync(0, 35));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.ListEntitiesAsync(new ClientOptions { BaseUrl = new Uri("ftp://bad") }));
        Assert.Equal(HttpStatusCode.OK, HttpStatusCode.OK);
    }

    [Fact]
    public async Task DefaultListEntitiesOverloadReachesOptions()
    {
        using var entities = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        HttpClient original = Http.Shared;
        Http.Shared = entities.Http;
        try
        {
            Assert.Empty(await Siconfi.ListEntitiesAsync().ConfigureAwait(true));
        }
        finally
        {
            Http.Shared = original;
        }
        using var rreo = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        Assert.Empty(await Siconfi.GetRreoAsync(2024, 1, 35, new Siconfi.GetRreoOptions { BaseUrl = new Uri("http://127.0.0.1:1") }, rreo.Http));
        using var rgf = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        Assert.Empty(await Siconfi.GetRgfAsync(2024, 1, 35, "E", new Siconfi.GetRgfOptions { BaseUrl = new Uri("http://127.0.0.1:1") }, rgf.Http));
        using var dca = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        Assert.Empty(await Siconfi.GetDcaAsync(2023, 35, new Siconfi.GetDcaOptions { BaseUrl = new Uri("http://127.0.0.1:1") }, dca.Http));
    }
}
