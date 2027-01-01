using Xunit;

namespace BrasilInterface.Apis.Tests;

/// <summary>What the Ipeadata client refuses to send, and the limits of the numbers it reads (ipeadata.R1 to R6).</summary>
public class IpeadataRequestTests
{
    private const string Metadata = "ipeadata.getMetadata";
    private const string Values = "ipeadata.getValues";

    private static async Task BadCode(string? code, ApiErrorKind kind = ApiErrorKind.InvalidArgument)
    {
        await Refused.ArgumentAsync(Metadata, "seriesCode", "ipeadata.R1", http => Ipeadata.GetMetadataAsync(code, null, http), kind).ConfigureAwait(true);
        await Refused.ArgumentAsync(Values, "seriesCode", "ipeadata.R1", http => Ipeadata.GetValuesAsync(code, null, http), kind).ConfigureAwait(true);
    }

    private static string Meta(string theme) =>
        $$"""{"value":[{"SERCODIGO":"S","SERNOME":"N","SERCOMENTARIO":"C","SERATUALIZACAO":"U","BASNOME":"B","FNTSIGLA":"FS","FNTNOME":"FN","FNTURL":"FU","PERNOME":"P","UNINOME":"UN","MULNOME":"M","SERSTATUS":"A","TEMCODIGO":{{theme}},"PAICODIGO":"BRA","SERNUMERICA":true}]}""";

    private static string Row(string value) =>
        $$"""{"value":[{"SERCODIGO":"S","VALDATA":"2026-01-01","VALVALOR":{{value}},"NIVNOME":"L","TERCODIGO":"T"}]}""";

    private static async Task<string?> ValueOf(string number)
    {
        using var script = new Script(Script.Reply(200, Row(number)));
        return Assert.Single(await Ipeadata.GetValuesAsync("S", null, script.Http).ConfigureAwait(true)).Value;
    }

    [Fact]
    public async Task ABadCodeNamesItsField()
    {
        await BadCode(null, ApiErrorKind.InvalidInput);
        await BadCode("S\uD800", ApiErrorKind.InvalidInput);
        await BadCode("S".PadRight(257));
        await BadCode(" ");
    }

    [Theory]
    [InlineData("-2147483648", -2147483648)]
    [InlineData("2147483647", 2147483647)]
    public async Task AThemeIsAnyInt32(string theme, long read)
    {
        using var script = new Script(Script.Reply(200, Meta(theme)));
        Assert.Equal(
            new SeriesMetadata("S", "N", "C", "U", "B", "FS", "FN", "FU", "P", "UN", "M", "A", read, "BRA", true),
            await Ipeadata.GetMetadataAsync("S", null, script.Http));
    }

    [Theory]
    [InlineData("-2147483649")]
    [InlineData("2147483648")]
    public Task AThemeOutsideInt32IsUpstream(string theme) =>
        Refused.ReplyAsync(Metadata, "C-ERR-2", 200, Meta(theme), http => Ipeadata.GetMetadataAsync("S", null, http));

    [Fact]
    public async Task AnExponentUpTo324IsWrittenOut()
    {
        Assert.Equal("1" + new string('0', 324), await ValueOf("1e324"));
        Assert.Equal("-0." + new string('0', 323) + "1", await ValueOf("-1E-324"));
        await Refused.ReplyAsync(Values, "C-ERR-2", 200, Row("1e325"), http => Ipeadata.GetValuesAsync("S", null, http));
        await Refused.ReplyAsync(Values, "C-ERR-2", 200, Row("1e-325"), http => Ipeadata.GetValuesAsync("S", null, http));
    }

    [Fact]
    public async Task A404NamesTheErrorRule()
    {
        await Refused.NotFoundAsync(Metadata, "ipeadata.R6", http => Ipeadata.GetMetadataAsync("S", null, http));
        await Refused.NotFoundAsync(Values, "ipeadata.R6", http => Ipeadata.GetValuesAsync("S", null, http));
    }
}
