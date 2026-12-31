using Xunit;

namespace BrasilInterface.Tests;

/// <summary>sped: structural envelope and line/register count checks (sped.R1 to R7).</summary>
public class SpedTests
{
    [Fact]
    public void AcceptsValidFileWithCrLfAndTrailingNewline()
    {
        const string content =
            "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\r\n" +
            "|9900|0000|1|\r\n" +
            "|9900|9900|4|\r\n" +
            "|9900|9990|1|\r\n" +
            "|9900|9999|1|\r\n" +
            "|9990|6|\r\n" +
            "|9999|7|\r\n";

        SpedCheckResult result = Sped.CheckStructure(content);

        Assert.True(result.Valid);
        Assert.Equal(7, result.LineCount);
        Assert.Empty(result.Issues);
    }

    [Fact]
    public void AcceptsValidFileWithoutTrailingNewlineAndLeapYearDate()
    {
        const string content =
            "|0000|018|0|29022024|29022024|EMPRESA|\n" +
            "|9999|2|";

        SpedCheckResult result = Sped.CheckStructure(content);

        Assert.True(result.Valid);
        Assert.Equal(2, result.LineCount);
        Assert.Empty(result.Issues);
    }

    [Fact]
    public void ReportsBadFramingAndBadRegisterAndMissingEnvelope()
    {
        const string content = "no pipes\n|\n|ab00|x|\n|9999|4|";

        SpedCheckResult result = Sped.CheckStructure(content);

        Assert.False(result.Valid);
        Assert.Equal(4, result.LineCount);
        Assert.Equal(
            [
                new SpedIssue(1, "", "bad_framing", "line must start and end with '|'"),
                new SpedIssue(2, "", "bad_framing", "line must start and end with '|'"),
                new SpedIssue(3, "ab00", "bad_register", "invalid register code: ab00"),
                new SpedIssue(1, "9999", "missing_opening", "first line must be register 0000"),
            ],
            result.Issues);
    }

    [Fact]
    public void ReportsMissingClosingWhenLastLineIsInvalidOrNot9999()
    {
        SpedCheckResult result = Sped.CheckStructure("|0000|018|0|01062026|30062026|\n|9999|3|\n");
        Assert.False(result.Valid);
        Assert.Contains(result.Issues, i => i.Code == "line_count_mismatch" && i.Line == 2);

        SpedCheckResult missingClose = Sped.CheckStructure("|0000|018|0|01062026|30062026|\n|0001|0|");
        Assert.False(missingClose.Valid);
        Assert.Contains(missingClose.Issues, i => i.Code == "missing_closing" && i.Line == 2 && i.Register == "0001");

        SpedCheckResult badLastLine = Sped.CheckStructure("|0000|018|0|01062026|30062026|\n|no-closing-pipe");
        Assert.False(badLastLine.Valid);
        Assert.Contains(badLastLine.Issues, i => i.Code == "bad_framing" && i.Line == 2);
        Assert.Contains(badLastLine.Issues, i => i.Code == "missing_closing" && i.Line == 2);
    }

    [Fact]
    public void ReportsInvalidCalendarDateAndNonNumericCounts()
    {
        const string content =
            "|0000|018|0|29022025|01032025|\n" +
            "|9900|0000|abc|\n" +
            "|9990|999999999999999999999999999|\n" +
            "|9999|x|";

        SpedCheckResult result = Sped.CheckStructure(content);

        Assert.False(result.Valid);
        Assert.Equal(4, result.LineCount);
        Assert.Equal(
            [
                new SpedIssue(1, "0000", "invalid_date_range", "invalid DT_INI or DT_FIN date"),
                new SpedIssue(2, "9900", "register_count_mismatch", "register 0000 count mismatch: declared abc, actual 1"),
                new SpedIssue(3, "9990", "block9_count_mismatch", "block 9 count mismatch: declared 999999999999999999999999999, actual 3"),
                new SpedIssue(4, "9999", "line_count_mismatch", "line count mismatch: declared x, actual 4"),
                new SpedIssue(0, "9900", "missing_register_count", "missing 9900 count for register 9900"),
                new SpedIssue(0, "9990", "missing_register_count", "missing 9900 count for register 9990"),
                new SpedIssue(0, "9999", "missing_register_count", "missing 9900 count for register 9999"),
            ],
            result.Issues);
    }

    [Fact]
    public void ReportsBlockCountMismatchAndDuplicateAndMissing9900()
    {
        const string content =
            "|0000|018|0|01062026|30062026|\n" +
            "|0990|9|\n" +
            "|9900|0000|1|\n" +
            "|9900|0000|1|\n" +
            "|9900|9900|3|\n" +
            "|9990|5|\n" +
            "|9999|7|";

        SpedCheckResult result = Sped.CheckStructure(content);

        Assert.False(result.Valid);
        Assert.Equal(7, result.LineCount);
        Assert.Equal(
            [
                new SpedIssue(2, "0990", "block_count_mismatch", "block 0 count mismatch: declared 9, actual 2"),
                new SpedIssue(4, "9900", "duplicate_register_count", "duplicate 9900 count for register 0000"),
                new SpedIssue(0, "0990", "missing_register_count", "missing 9900 count for register 0990"),
                new SpedIssue(0, "9990", "missing_register_count", "missing 9900 count for register 9990"),
                new SpedIssue(0, "9999", "missing_register_count", "missing 9900 count for register 9999"),
            ],
            result.Issues);
    }

    [Fact]
    public void SkipsDateRangeWhenDatesAreNotEightDigits()
    {
        SpedCheckResult result = Sped.CheckStructure("|0000|018|0|||EMPRESA|\n|9999|2|");
        Assert.True(result.Valid);
        Assert.Empty(result.Issues);

        SpedCheckResult shortRow = Sped.CheckStructure("|0000|\n|9999|2|");
        Assert.True(shortRow.Valid);

        SpedCheckResult noParsed = Sped.CheckStructure("no pipes");
        Assert.False(noParsed.Valid);
        Assert.Contains(noParsed.Issues, i => i.Code == "missing_opening");
        Assert.Contains(noParsed.Issues, i => i.Code == "missing_closing");

        SpedCheckResult reversed = Sped.CheckStructure("|0000|018|0|30062026|01062026|\n|9999|2|");
        Assert.Contains(reversed.Issues, i => i.Code == "invalid_date_range");

        foreach (string badDate in new[] { "01010000", "01002026", "01132026", "00012026" })
        {
            SpedCheckResult bad = Sped.CheckStructure($"|0000|018|0|{badDate}|01062026|\n|9999|2|");
            Assert.Contains(bad.Issues, i => i.Code == "invalid_date_range");
        }

        SpedCheckResult absentTarget = Sped.CheckStructure("|0000|018|0|01062026|30062026|\n|9900|C100|1|\n|9999|3|");
        Assert.Contains(absentTarget.Issues, i => i.Code == "register_count_mismatch");
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("   \r\n\t  ")]
    public void RejectsNullOrWhitespaceWithR1(string? value)
    {
        BrasilInterfaceException error = Assert.Throws<BrasilInterfaceException>(() => Sped.CheckStructure(value));
        Assert.Equal(ErrorKind.InvalidInput, error.Kind);
        Assert.Equal("sped.checkStructure", error.Function);
        Assert.Equal("sped.R1", error.Rule);
    }
}
