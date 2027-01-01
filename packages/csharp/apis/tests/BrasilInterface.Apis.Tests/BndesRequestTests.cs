using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the BNDES client sends, what it refuses to send, and the records it reads (bndes.R1 to R8).</summary>
public class BndesRequestTests
{
    private const string Search = "bndes.searchDatasets";
    private const string Get = "bndes.getDataset";
    private const string Root = "https://dadosabertos.bndes.gov.br/api/3/action";
    private const string Dataset = """{"success":true,"result":{"id":"1","name":"n","title":"t","notes":"d","url":"https://x","organization":{"title":"o"},"license_title":"l","metadata_modified":"m","tags":[{"name":"tag"}],"resources":[{"id":"r","name":"rn","format":"CSV","url":"https://y","description":"rd","size":12,"last_modified":"rm"}]}}""";
    private const string Row = """{"id":"1","name":"n","title":"t","notes":"d","url":"https://x","organization":{"title":"o"},"metadata_modified":"m","num_resources":3}""";

    private static Task BadSearch(string field, BndesDatasetSearchQuery? query) =>
        Refused.ArgumentAsync(Search, field, "bndes.R1", http => Bndes.SearchDatasetsAsync(query, null, http));

    private static Task BadName(string? name, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(Get, "name", "bndes.R2", http => Bndes.GetDatasetAsync(name, null, http), kind);

    private static string Found(long count, int rows) =>
        $$"""{"success":true,"result":{"count":{{count}},"results":[{{string.Join(',', Enumerable.Repeat(Row, rows))}}] } }""";

    [Fact]
    public async Task ABadSearchNamesItsField()
    {
        await BadSearch("query", null);
        await BadSearch("query", new(null!));
        await BadSearch("query", new("a\uD800"));
        await BadSearch("query", new("a".PadRight(257)));
        await BadSearch("query", new(" "));
        await BadSearch("page", new("a", 0));
        await BadSearch("page", new("a", 450_359_962_737_050));
    }

    [Fact]
    public async Task ABadNameNamesItsField()
    {
        await BadName(null, ApiErrorKind.InvalidInput);
        await BadName("a\uD800", ApiErrorKind.InvalidInput);
        await BadName("a".PadRight(257));
        await BadName(" ");
    }

    [Fact]
    public async Task TheUrlEncodesTheTextAndTakesTheLastPage()
    {
        Assert.Equal(
            $"{Root}/package_search?q=a%20%26%2B%23%C3%A9-._~&rows=20&start=9007199254740960",
            await Refused.UrlAsync(Found(0, 0), http => Bndes.SearchDatasetsAsync(new(" a &+#é-._~ ", 450_359_962_737_049), null, http)));
        Assert.Equal($"{Root}/package_show?id=a%26b", await Refused.UrlAsync(Dataset, http => Bndes.GetDatasetAsync("a&b", null, http)));
    }

    [Theory]
    [InlineData(21, false)]
    [InlineData(22, true)]
    public async Task ACountOverTheRowsReadMeansAnotherPage(long count, bool more)
    {
        using var script = new Script(Script.Reply(200, Found(count, 1)));
        BndesDatasetPage page = await Bndes.SearchDatasetsAsync(new("a", 2), null, script.Http);
        Assert.Equal(new BndesDatasetSummary("1", "n", "t", "d", "https://x", "o", "m", 3), Assert.Single(page.Items));
        Assert.Equal(more, page.HasMore);
    }

    [Fact]
    public async Task ADatasetHasEveryFieldOfTheReply()
    {
        using var script = new Script(Script.Reply(200, Dataset));
        BndesDataset? dataset = await Bndes.GetDatasetAsync("n", null, script.Http);
        Assert.NotNull(dataset);
        Assert.Equal(("1", "n", "t", "d", "https://x"), (dataset.Id, dataset.Name, dataset.Title, dataset.Notes, dataset.Link));
        Assert.Equal(("o", "l", "m"), (dataset.Organization, dataset.LicenseTitle, dataset.ModifiedAt));
        Assert.Equal(["tag"], dataset.Tags);
        Assert.Equal(new BndesDatasetResource("r", "rn", "CSV", "https://y", "rd", 12, "rm"), Assert.Single(dataset.Resources));
    }

    [Fact]
    public async Task OnlySuccessTrueIsRead()
    {
        string failed = Found(1, 1).Replace("\"success\":true", "\"success\":false", StringComparison.Ordinal);
        await Refused.ReplyAsync(Search, "C-ERR-2", 200, failed, http => Bndes.SearchDatasetsAsync(new("a"), null, http));
        await Refused.NotFoundAsync(Search, "C-ERR-2", http => Bndes.SearchDatasetsAsync(new("a"), null, http));
    }
}
