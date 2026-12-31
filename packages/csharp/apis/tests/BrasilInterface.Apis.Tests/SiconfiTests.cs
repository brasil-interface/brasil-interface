using System.Net;
using System.Text.Json.Nodes;
using BrasilInterface.Apis.Eval;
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
            Siconfi.GetRreoAsync(null, null, script.Http))).Rule);
        Assert.Equal("siconfi.R4", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(new RreoQuery(2024, 1, 35, (StatementType)99), null, script.Http))).Rule);
        Assert.Equal("siconfi.R7", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(new RreoQuery(2024, 1, 35, Annex: new string('a', 257)), null, script.Http))).Rule);
        Assert.Equal("siconfi.R7", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(new RreoQuery(2024, 1, 35, Annex: "a\uD800"), null, script.Http))).Rule);
        Assert.Equal("siconfi.R7", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(new RreoQuery(2024, 1, 35, Annex: "   "), null, script.Http))).Rule);
        Assert.Equal("siconfi.R4", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRreoAsync(new RreoQuery(0, 1, 35), null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(null, null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, "E", (Periodicity)99), null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, "E", StatementType: (StatementType)99), null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, new string('E', 257)), null, script.Http))).Rule);
        var missing = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, null), null, script.Http));
        Assert.Equal((ApiErrorKind.InvalidArgument, "siconfi.R5"), (missing.Kind, missing.Rule));
        var broken = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, "E\uD800"), null, script.Http));
        Assert.Equal((ApiErrorKind.InvalidArgument, "siconfi.R5"), (broken.Kind, broken.Rule));
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, "EE"), null, script.Http))).Rule);
        Assert.Equal("siconfi.R5", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetRgfAsync(new RgfQuery(2024, 3, 35, "E", Periodicity.Semestral), null, script.Http))).Rule);
        Assert.Equal("siconfi.R6", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetDcaAsync(null, null, script.Http))).Rule);
        Assert.Equal("siconfi.R6", (await Assert.ThrowsAsync<BrasilInterfaceApiException>(() =>
            Siconfi.GetDcaAsync(new DcaQuery(0, 35), null, script.Http))).Rule);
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
        var rreoRows = await Siconfi.GetRreoAsync(new RreoQuery(2024, 1, 35, StatementType.Simplified, "RREO-Anexo 01 é"), null, rreo.Http);
        Assert.Single(rreoRows);

        using var rgf = new Script(
            Script.Reply(200, "{\"items\":[{\"exercicio\":2024,\"periodo\":1,\"periodicidade\":\"S\",\"instituicao\":\"C\",\"cod_ibge\":4305371,\"uf\":\"RS\",\"co_poder\":\"E\",\"populacao\":1,\"anexo\":\"RGF-Anexo 01\",\"esfera\":\"M\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":-1.5}],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"),
            Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        var rgfRows = await Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 4305371, "e", Periodicity.Semestral, StatementType.Simplified, "RGF-Anexo 01._~"), null, rgf.Http);
        Assert.Single(rgfRows);
        foreach (string pw in new[] { "L", "J", "M", "D" })
        {
            Assert.Empty(await Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, pw), null, rgf.Http));
        }

        using var dca = new Script(Script.Reply(200,
            "{\"items\":[{\"exercicio\":2023,\"instituicao\":\"SP\",\"cod_ibge\":35,\"uf\":\"SP\",\"anexo\":\"DCA-Anexo I-AB\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":0,\"populacao\":1}],\"hasMore\":false}"));
        var dcaRows = await Siconfi.GetDcaAsync(new DcaQuery(2023, 35, "DCA-Anexo I-AB!"), null, dca.Http);
        Assert.Single(dcaRows);
        Assert.Contains("no_anexo=DCA-Anexo%20I-AB%21", dca.Uris[0], StringComparison.Ordinal);

        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.GetRreoAsync(new RreoQuery(0, 1, 35)));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.GetRgfAsync(new RgfQuery(0, 1, 35, "E")));
        await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.GetDcaAsync(new DcaQuery(0, 35)));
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
        var local = new ClientOptions { BaseUrl = new Uri("http://127.0.0.1:1") };
        using var rreo = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        Assert.Empty(await Siconfi.GetRreoAsync(new RreoQuery(2024, 1, 35), local, rreo.Http));
        using var rgf = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        Assert.Empty(await Siconfi.GetRgfAsync(new RgfQuery(2024, 1, 35, "E"), local, rgf.Http));
        using var dca = new Script(Script.Reply(200, "{\"items\":[],\"hasMore\":false}"));
        Assert.Empty(await Siconfi.GetDcaAsync(new DcaQuery(2023, 35), local, dca.Http));
    }

    [Fact]
    public async Task EvalRecordRejectsIntegerEnumAndBadJsonWithoutCrashing()
    {
        JsonObject intEnum = await Program.RespondAsync(
            """{"fn":"siconfi.getRreo","args":[{"year":2024,"period":1,"entityCode":35,"statementType":0}],"options":{}}""");
        Assert.Null(intEnum["crash"]);
        Assert.Equal("invalid_argument", intEnum["error"]?["kind"]?.GetValue<string>());
        Assert.Equal("statementType", intEnum["error"]?["field"]?.GetValue<string>());
        Assert.Equal("siconfi.R4", intEnum["error"]?["rule"]?.GetValue<string>());

        JsonObject badYear = await Program.RespondAsync(
            """{"fn":"siconfi.getDca","args":[{"year":"nope","entityCode":35}],"options":{}}""");
        Assert.Null(badYear["crash"]);
        Assert.Equal("invalid_argument", badYear["error"]?["kind"]?.GetValue<string>());
        Assert.Equal("year", badYear["error"]?["field"]?.GetValue<string>());
        Assert.Equal("siconfi.R6", badYear["error"]?["rule"]?.GetValue<string>());
    }
}
