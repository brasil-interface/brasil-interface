using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the ANEEL client sends, what it refuses to send, and the records it reads (aneel.R1 to R9).</summary>
public class AneelRequestTests
{
    private const string Flags = "aneel.listTariffFlags";
    private const string Datasets = "aneel.searchDatasets";
    private const string Root = "https://dadosabertos.aneel.gov.br/api/3/action";
    private const string FlagRow = """{"_id":7,"DatGeracaoConjuntoDados":"2026-12-02","DatCompetencia":"2026-11-01","NomBandeiraAcionada":"Verde","VlrAdicionalBandeira":",00"}""";
    private const string DatasetRow = """{"id":"1","name":"n","title":"t","notes":"d","organization":{"title":"o"},"num_resources":3,"metadata_modified":"m","license_title":"l"}""";

    private static Task BadSearch(string field, string rule, AneelDatasetSearchQuery? query, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(Datasets, field, rule, http => Aneel.SearchDatasetsAsync(query, null, http), kind);

    private static string Reply(string count, string list, long total, string row) =>
        $$"""{"success":true,"result":{"{{count}}":{{total}},"{{list}}":[{{row}}]} }""";

    [Fact]
    public async Task ABadArgumentNamesItsField()
    {
        await Refused.ArgumentAsync(Flags, "page", "aneel.R1", http => Aneel.ListTariffFlagsAsync(0, null, http));
        await Refused.ArgumentAsync(Flags, "page", "aneel.R1", http => Aneel.ListTariffFlagsAsync(1_000_001, null, http));
        await BadSearch("query", "aneel.R4", null);
        await BadSearch("query", "aneel.R4", new() { Query = null! }, ApiErrorKind.InvalidInput);
        await BadSearch("query", "aneel.R4", new() { Query = "a\uD800" }, ApiErrorKind.InvalidInput);
        await BadSearch("query", "aneel.R4", new() { Query = "a".PadRight(257) });
        await BadSearch("query", "aneel.R4", new() { Query = " " });
        await BadSearch("page", "aneel.R1", new() { Query = "a", Page = 1_000_001 });
    }

    [Fact]
    public async Task TheUrlEncodesTheTextAndTakesTheLastPage()
    {
        Assert.Equal(
            $"{Root}/package_search?q=a%20%26%2B%23%C3%A9-._~&rows=20&start=19999980",
            await Refused.UrlAsync(Reply("count", "results", 0, ""), http => Aneel.SearchDatasetsAsync(new() { Query = " a &+#é-._~ ", Page = 1_000_000 }, null, http)));
        Assert.Equal(
            $"{Root}/datastore_search?resource_id=0591b8f6-fe54-437b-b72b-1aa2efd46e42&limit=50&offset=49999950",
            await Refused.UrlAsync(Reply("total", "records", 0, ""), http => Aneel.ListTariffFlagsAsync(1_000_000, null, http)));
    }

    [Theory]
    [InlineData(51, false)]
    [InlineData(52, true)]
    public async Task AFlagPageHasEveryFieldAndKnowsWhetherThereIsMore(long total, bool more)
    {
        using var script = new Script(Script.Reply(200, Reply("total", "records", total, FlagRow)));
        TariffFlagPage page = await Aneel.ListTariffFlagsAsync(2, null, script.Http);
        Assert.Equal(new TariffFlag(7, "2026-12-02", "2026-11-01", "Verde", ",00"), Assert.Single(page.Items));
        Assert.Equal(more, page.HasMore);
    }

    [Theory]
    [InlineData(21, false)]
    [InlineData(22, true)]
    public async Task ADatasetPageHasEveryFieldAndKnowsWhetherThereIsMore(long count, bool more)
    {
        using var script = new Script(Script.Reply(200, Reply("count", "results", count, DatasetRow)));
        AneelDatasetPage page = await Aneel.SearchDatasetsAsync(new() { Query = "a", Page = 2 }, null, script.Http);
        Assert.Equal(new AneelDatasetSummary("1", "n", "t", "d", "o", 3, "m", "l"), Assert.Single(page.Items));
        Assert.Equal(more, page.HasMore);
    }

    [Fact]
    public Task OnlySuccessTrueIsRead() =>
        Refused.ReplyAsync(
            Flags,
            "C-ERR-2",
            200,
            Reply("total", "records", 1, FlagRow).Replace("\"success\":true", "\"success\":false", StringComparison.Ordinal),
            http => Aneel.ListTariffFlagsAsync(1, null, http));

    [Fact]
    public async Task A404NamesTheErrorRule()
    {
        await Refused.NotFoundAsync(Flags, "aneel.R7", http => Aneel.ListTariffFlagsAsync(1, null, http));
        await Refused.NotFoundAsync(Datasets, "aneel.R7", http => Aneel.SearchDatasetsAsync(new() { Query = "a" }, null, http));
    }
}
