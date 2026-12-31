using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the SICONFI client sends and what it refuses to send (siconfi.R2 to R10).</summary>
public class SiconfiRequestTests
{
    private const string Rreo = "siconfi.getRreo";
    private const string Rgf = "siconfi.getRgf";
    private const string Dca = "siconfi.getDca";
    private const string Root = "https://apidatalake.tesouro.gov.br/ords/siconfi/tt";
    private const string Empty = """{"items":[],"hasMore":false}""";
    private const string Entity = """{"cod_ibge":1,"ente":"U","capital":"0  ","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}""";

    private static readonly RreoQuery GoodRreo = new(2024, 1, 3550308);
    private static readonly RgfQuery GoodRgf = new(2024, 1, 3550308, "E");
    private static readonly DcaQuery GoodDca = new(2023, 3550308);

    private static Task BadRreo(string field, string rule, RreoQuery? query) =>
        Refused.ArgumentAsync(Rreo, field, rule, http => Siconfi.GetRreoAsync(query, null, http));

    private static Task BadRgf(string field, string rule, RgfQuery? query, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(Rgf, field, rule, http => Siconfi.GetRgfAsync(query, null, http), kind);

    private static Task BadDca(string field, string rule, DcaQuery? query) =>
        Refused.ArgumentAsync(Dca, field, rule, http => Siconfi.GetDcaAsync(query, null, http));

    private static Task<string> RreoUrl(RreoQuery query) => Refused.UrlAsync(Empty, http => Siconfi.GetRreoAsync(query, null, http));

    private static Task<string> RgfUrl(RgfQuery query) => Refused.UrlAsync(Empty, http => Siconfi.GetRgfAsync(query, null, http));

    private static Task<string> DcaUrl(DcaQuery query) => Refused.UrlAsync(Empty, http => Siconfi.GetDcaAsync(query, null, http));

    [Fact]
    public async Task ABadRreoQueryNamesItsField()
    {
        await BadRreo("query", "siconfi.R4", null);
        await BadRreo("year", "siconfi.R4", GoodRreo with { Year = 0 });
        await BadRreo("year", "siconfi.R4", GoodRreo with { Year = 10000 });
        await BadRreo("period", "siconfi.R4", GoodRreo with { Period = 0 });
        await BadRreo("period", "siconfi.R4", GoodRreo with { Period = 7 });
        await BadRreo("entityCode", "siconfi.R4", GoodRreo with { EntityCode = 0 });
        await BadRreo("entityCode", "siconfi.R4", GoodRreo with { EntityCode = 10_000_000 });
        await BadRreo("statementType", "siconfi.R4", GoodRreo with { StatementType = (StatementType)99 });
        await BadRreo("annex", "siconfi.R7", GoodRreo with { Annex = "a".PadRight(257) });
        await BadRreo("annex", "siconfi.R7", GoodRreo with { Annex = "a\uD800" });
        await BadRreo("annex", "siconfi.R7", GoodRreo with { Annex = "  " });
    }

    [Fact]
    public async Task ABadRgfQueryNamesItsField()
    {
        await BadRgf("query", "siconfi.R5", null);
        await BadRgf("periodicity", "siconfi.R5", GoodRgf with { Periodicity = (Periodicity)99 });
        await BadRgf("year", "siconfi.R5", GoodRgf with { Year = 0 });
        await BadRgf("period", "siconfi.R5", GoodRgf with { Period = 4 });
        await BadRgf("period", "siconfi.R5", GoodRgf with { Period = 3, Periodicity = Periodicity.Semestral });
        await BadRgf("entityCode", "siconfi.R5", GoodRgf with { EntityCode = 0 });
        await BadRgf("entityCode", "siconfi.R5", GoodRgf with { EntityCode = 10_000_000 });
        await BadRgf("power", "siconfi.R5", GoodRgf with { Power = "X" });
        await BadRgf("power", "siconfi.R5", GoodRgf with { Power = "E".PadRight(257) });
        await BadRgf("power", "siconfi.R5", GoodRgf with { Power = null }, ApiErrorKind.InvalidInput);
        await BadRgf("power", "siconfi.R5", GoodRgf with { Power = "E\uD800" }, ApiErrorKind.InvalidInput);
        await BadRgf("statementType", "siconfi.R5", GoodRgf with { StatementType = (StatementType)99 });
        await BadRgf("annex", "siconfi.R7", GoodRgf with { Annex = "" });
    }

    [Fact]
    public async Task ABadDcaQueryNamesItsField()
    {
        await BadDca("query", "siconfi.R6", null);
        await BadDca("year", "siconfi.R6", GoodDca with { Year = 10000 });
        await BadDca("entityCode", "siconfi.R6", GoodDca with { EntityCode = 0 });
        await BadDca("annex", "siconfi.R7", GoodDca with { Annex = " " });
    }

    [Fact]
    public async Task TheRreoUrlHasEveryParameter()
    {
        Assert.Equal($"{Root}/rreo?an_exercicio=1&nr_periodo=1&co_tipo_demonstrativo=RREO&id_ente=1", await RreoUrl(new RreoQuery(1, 1, 1)));
        Assert.Equal(
            $"{Root}/rreo?an_exercicio=9999&nr_periodo=6&co_tipo_demonstrativo=RREO%20Simplificado&id_ente=9999999&no_anexo=RREO-Anexo%2001%20%26%20%C3%A9._~",
            await RreoUrl(new RreoQuery(9999, 6, 9_999_999, StatementType.Simplified, " RREO-Anexo 01 & é._~ ")));
    }

    [Fact]
    public async Task TheRgfUrlHasEveryParameter()
    {
        Assert.Equal(
            $"{Root}/rgf?an_exercicio=2024&in_periodicidade=Q&nr_periodo=3&co_tipo_demonstrativo=RGF&co_poder=E&id_ente=3550308",
            await RgfUrl(GoodRgf with { Period = 3, Power = " e " }));
        Assert.Equal(
            $"{Root}/rgf?an_exercicio=2024&in_periodicidade=S&nr_periodo=2&co_tipo_demonstrativo=RGF%20Simplificado&co_poder=L&id_ente=3550308&no_anexo=RGF-Anexo%2001",
            await RgfUrl(new RgfQuery(2024, 2, 3550308, "L", Periodicity.Semestral, StatementType.Simplified, "RGF-Anexo 01")));
    }

    [Fact]
    public async Task TheDcaUrlHasEveryParameter()
    {
        Assert.Equal($"{Root}/dca?an_exercicio=2023&id_ente=3550308", await DcaUrl(GoodDca));
        Assert.Equal($"{Root}/dca?an_exercicio=2023&id_ente=3550308&no_anexo=DCA-Anexo%20I-AB", await DcaUrl(GoodDca with { Annex = "DCA-Anexo I-AB" }));
    }

    [Fact]
    public async Task ASecondPageStartsAtTheItemsReadSoFar()
    {
        string more = $$"""{"items":[{{Entity}},{{Entity}}],"hasMore":true}""";
        string last = $$"""{"items":[{{Entity}}],"hasMore":false}""";
        using var script = new Script(Script.Reply(200, more), Script.Reply(200, more), Script.Reply(200, last));
        Assert.Equal(5, (await Siconfi.ListEntitiesAsync(null, script.Http)).Count);
        Assert.Equal([$"{Root}/entes", $"{Root}/entes?offset=2", $"{Root}/entes?offset=4"], script.Uris);
    }

    [Fact]
    public async Task TheClientReadsTwentyPagesAndNoMore()
    {
        string more = $$"""{"items":[{{Entity}}],"hasMore":true}""";
        string last = $$"""{"items":[{{Entity}}],"hasMore":false}""";
        using var twenty = new Script([.. Enumerable.Repeat(Script.Reply(200, more), 19), Script.Reply(200, last)]);
        Assert.Equal(20, (await Siconfi.ListEntitiesAsync(null, twenty.Http)).Count);

        using var over = new Script([.. Enumerable.Repeat(Script.Reply(200, more), 21)]);
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => Siconfi.ListEntitiesAsync(null, over.Http));
        Assert.Equal((ApiErrorKind.Upstream, "siconfi.R2"), (error.Kind, error.Rule));
        Assert.Equal(20, over.Uris.Count);
    }

    [Fact]
    public Task A404NamesTheErrorRule() =>
        Refused.NotFoundAsync(Dca, "siconfi.R9", http => Siconfi.GetDcaAsync(GoodDca, null, http));
}
