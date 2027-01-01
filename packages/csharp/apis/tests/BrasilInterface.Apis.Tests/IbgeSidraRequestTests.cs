using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the SIDRA client sends and what it refuses to send (ibgeSidra.R1 to R8).</summary>
public class IbgeSidraRequestTests
{
    private const string Fn = "ibgeSidra.query";
    private const string HeaderOnly = """[{"NC":"Nível Territorial (Código)","V":"Valor"}]""";
    private static readonly SidraQuery Good = new("1612", "1", "all", "214", "2023");

    private static Task Bad(string field, string rule, SidraQuery? query) =>
        Refused.ArgumentAsync(Fn, field, rule, http => IbgeSidra.QueryAsync(query, null, http));

    private static Task<string> Url(SidraQuery query) => Refused.UrlAsync(HeaderOnly, http => IbgeSidra.QueryAsync(query, null, http));

    [Fact]
    public async Task AFieldThatIsNotTextNamesItself()
    {
        await Bad("query", "ibgeSidra.R1", null);
        await Bad("table", "ibgeSidra.R1", Good with { Table = null! });
        await Bad("table", "ibgeSidra.R1", Good with { Table = "1\uD800" });
        await Bad("table", "ibgeSidra.R1", Good with { Table = "1".PadRight(257) });
        await Bad("table", "ibgeSidra.R1", Good with { Table = " " });
        await Bad("classifications", "ibgeSidra.R1", Good with { Classifications = [null!] });
    }

    [Fact]
    public async Task AFieldOutsideTheGrammarNamesItself()
    {
        await Bad("table", "ibgeSidra.R2", Good with { Table = "all" });
        await Bad("territoryLevel", "ibgeSidra.R2", Good with { TerritoryLevel = "n1" });
        await Bad("territory", "ibgeSidra.R2", Good with { Territory = "1/2" });
        await Bad("variable", "ibgeSidra.R2", Good with { Variable = "1-2" });
        await Bad("period", "ibgeSidra.R2", Good with { Period = "last 0" });
        await Bad("id", "ibgeSidra.R2", Good with { Classifications = [new("c81", "all")] });
        await Bad("categories", "ibgeSidra.R2", Good with { Classifications = [new("81", "first")] });
    }

    [Fact]
    public async Task TenClassificationsAreAcceptedInOrderAndElevenAreNot()
    {
        List<SidraClassificationFilter> ten = [.. Enumerable.Range(1, 10).Select(i => new SidraClassificationFilter($"{i}", $"{i}0,{i}5"))];
        string path = string.Concat(ten.Select(filter => $"/c{filter.Id}/{filter.Categories}"));
        Assert.Equal($"https://apisidra.ibge.gov.br/values/t/1612/n1/all/v/allxp/p/last%202{path}", await Url(Good with { Variable = "allxp", Period = "last 2", Classifications = ten }));
        await Bad("classifications", "ibgeSidra.R2", Good with { Classifications = [.. ten, new("11", "all")] });
    }

    [Fact]
    public async Task ARefusedQueryNamesTheArgument()
    {
        using var script = new Script(Script.Reply(400, "Tabela 999999: Tabela inválida"));
        BrasilInterfaceApiException error = await Assert.ThrowsAsync<BrasilInterfaceApiException>(() => IbgeSidra.QueryAsync(Good, null, script.Http));
        Assert.Equal((ApiErrorKind.InvalidInput, Fn, "query", "ibgeSidra.R6"), (error.Kind, error.Function, error.Field, error.Rule));
    }

    [Fact]
    public Task A404NamesTheErrorRule() =>
        Refused.NotFoundAsync(Fn, "ibgeSidra.R6", http => IbgeSidra.QueryAsync(Good, null, http));
}
