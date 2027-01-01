using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the bcbRates client sends, what it refuses to send, and where a page ends (bcbRates.R1 to R11).</summary>
public class BcbRatesRequestTests
{
    private const string Home = "bcbRates.listHomeLoanRates";
    private const string Daily = "bcbRates.listDailyRates";
    private const string Root = "https://olinda.bcb.gov.br/olinda/servico/taxaJuros/versao/v2/odata";
    private const string Empty = """{"value":[]}""";
    private const string HomeRow = """{"Mes":"Out-2026","Modalidade":"M","Posicao":1,"InstituicaoFinanceira":"B","TaxaJurosAoMes":0.95,"TaxaJurosAoAno":12.00,"cnpj8":"00000001","anoMes":"2026-10"}""";
    private const string DailyRow = """{"InicioPeriodo":"2026-12-01","FimPeriodo":"2026-12-07","Segmento":"S","Modalidade":"M","Posicao":1,"InstituicaoFinanceira":"B","TaxaJurosAoMes":2.5,"TaxaJurosAoAno":34.49,"cnpj8":"00000001"}""";

    private static Task BadHome(string field, string rule, HomeLoanRatesQuery? query, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(Home, field, rule, http => BcbRates.ListHomeLoanRatesAsync(query, null, http), kind);

    private static Task BadDaily(string field, string rule, DailyRatesQuery? query, ApiErrorKind kind = ApiErrorKind.InvalidArgument) =>
        Refused.ArgumentAsync(Daily, field, rule, http => BcbRates.ListDailyRatesAsync(query, null, http), kind);

    private static Task<string> HomeUrl(HomeLoanRatesQuery query) => Refused.UrlAsync(Empty, http => BcbRates.ListHomeLoanRatesAsync(query, null, http));

    private static Task<string> DailyUrl(DailyRatesQuery query) => Refused.UrlAsync(Empty, http => BcbRates.ListDailyRatesAsync(query, null, http));

    private static string Rows(string row, int count) => $$"""{"value":[{{string.Join(',', Enumerable.Repeat(row, count))}}]}""";

    [Fact]
    public async Task ABadHomeLoanQueryNamesItsField()
    {
        await BadHome("query", "bcbRates.R1", null);
        await BadHome("yearMonth", "bcbRates.R1", new(null), ApiErrorKind.InvalidInput);
        await BadHome("yearMonth", "bcbRates.R1", new("2026-10\uD800"), ApiErrorKind.InvalidInput);
        await BadHome("yearMonth", "bcbRates.R1", new("2026-10".PadRight(257)));
        await BadHome("yearMonth", "bcbRates.R1", new("2026-13"));
        await BadHome("yearMonth", "bcbRates.R1", new("2026-00"));
        await BadHome("modality", "bcbRates.R2", new("2026-10", "M".PadRight(257)));
        await BadHome("modality", "bcbRates.R2", new("2026-10", "\uDC00"), ApiErrorKind.InvalidInput);
        await BadHome("modality", "bcbRates.R2", new("2026-10", " "));
        await BadHome("page", "bcbRates.R3", new("2026-10", null, 0));
        await BadHome("page", "bcbRates.R3", new("2026-10", null, 10_000_001));
    }

    [Fact]
    public async Task ABadDailyQueryNamesItsField()
    {
        await BadDaily("query", "bcbRates.R1", null);
        await BadDaily("startDate", "bcbRates.R9", new(null), ApiErrorKind.InvalidInput);
        await BadDaily("startDate", "bcbRates.R9", new("2026-02-30"));
        await BadDaily("segment", "bcbRates.R9", new("2026-12-01", " "));
        await BadDaily("modality", "bcbRates.R2", new("2026-12-01", null, " "));
        await BadDaily("page", "bcbRates.R3", new("2026-12-01", null, null, 0));
    }

    [Theory]
    [InlineData("2026-01")]
    [InlineData("2026-09")]
    [InlineData("2026-10")]
    [InlineData("2026-12")]
    public async Task EveryMonthOfTheYearIsAccepted(string month) =>
        Assert.Equal(
            $"{Root}/TaxasJurosMensalPorMes?$filter=anoMes%20eq%20%27{month}%27&$top=101&$skip=0&$format=json",
            await HomeUrl(new(month)));

    [Fact]
    public async Task TheUrlHasTheFiltersAndTheRowsToSkip()
    {
        Assert.Equal(
            $"{Root}/TaxasJurosMensalPorMes?$filter=anoMes%20eq%20%272026-10%27%20and%20Modalidade%20eq%20%27D%27%27%C3%A9%20%26%20-._~%27&$top=101&$skip=999999900&$format=json",
            await HomeUrl(new("2026-10", "D'é & -._~", 10_000_000)));
        Assert.Equal(
            $"{Root}/TaxasJurosDiariaPorInicioPeriodo?$filter=InicioPeriodo%20eq%20%272026-12-01%27%20and%20Segmento%20eq%20%27S%27%20and%20Modalidade%20eq%20%27M%27&$top=101&$skip=100&$format=json",
            await DailyUrl(new("2026-12-01", "S", "M", 2)));
        Assert.Equal(
            $"{Root}/ConsultaDatas?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json",
            await Refused.UrlAsync(Empty, http => BcbRates.ListDailyPeriodsAsync(null, http)));
    }

    [Theory]
    [InlineData(100, 100, false)]
    [InlineData(101, 100, true)]
    public async Task OnlyARowOver100MeansAnotherPage(int sent, int read, bool more)
    {
        using var script = new Script(Script.Reply(200, Rows(HomeRow, sent)), Script.Reply(200, Rows(DailyRow, sent)));
        HomeLoanRatePage home = await BcbRates.ListHomeLoanRatesAsync(new("2026-10"), null, script.Http);
        Assert.Equal((read, more), (home.Items.Count, home.HasMore));
        DailyRatePage daily = await BcbRates.ListDailyRatesAsync(new("2026-12-01"), null, script.Http);
        Assert.Equal((read, more), (daily.Items.Count, daily.HasMore));
    }

    [Fact]
    public async Task A404NamesTheErrorRule()
    {
        await Refused.NotFoundAsync(Home, "bcbRates.R6", http => BcbRates.ListHomeLoanRatesAsync(new("2026-10"), null, http));
        await Refused.NotFoundAsync(Daily, "bcbRates.R6", http => BcbRates.ListDailyRatesAsync(new("2026-12-01"), null, http));
        await Refused.NotFoundAsync("bcbRates.listDailyPeriods", "bcbRates.R6", http => BcbRates.ListDailyPeriodsAsync(null, http));
    }
}
