using Xunit;

namespace BrasilInterface.Tests;

/// <summary>Every wrong field of a termination names itself and its rule (termination.R1, R2, C-ERR-3).</summary>
public class TerminationFieldTests
{
    private static readonly TerminationInput Good = new()
    {
        GrossSalary = "3000.00",
        AdmissionDate = "2024-01-10",
        TerminationDate = "2026-06-15",
        TerminationType = "resignation",
        NoticeMode = "worked",
    };

    private static void Bad(string field, string rule, TerminationInput? input) =>
        Refused.Argument("termination.calculate", field, rule, () => Termination.Calculate(input));

    [Fact]
    public void ANullRecordNamesTheRecord() => Bad("fields", "termination.R1", null);

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("-1")]
    [InlineData("1.234")]
    public void AWrongAmountNamesItself(string? amount)
    {
        Bad("grossSalary", "termination.R1", Good with { GrossSalary = amount! });
        if (amount is not null)
        {
            Bad("fgtsBalance", "termination.R1", Good with { FgtsBalance = amount });
        }
    }

    [Theory]
    [InlineData(null)]
    [InlineData("15/06/2026")]
    [InlineData("2026-13-01")]
    [InlineData("2026-02-29")]
    public void AWrongDateNamesItself(string? date)
    {
        Bad("admissionDate", "termination.R1", Good with { AdmissionDate = date! });
        Bad("terminationDate", "termination.R1", Good with { TerminationDate = date! });
    }

    [Fact]
    public void AnEndBeforeTheStartNamesTheEnd() =>
        Bad("terminationDate", "termination.R1", Good with { TerminationDate = "2024-01-09" });

    [Theory]
    [InlineData(null)]
    [InlineData("other")]
    public void AWrongTypeOrNoticeNamesItself(string? value)
    {
        Bad("terminationType", "termination.R2", Good with { TerminationType = value! });
        Bad("noticeMode", "termination.R2", Good with { NoticeMode = value! });
    }

    [Fact]
    public void ANegativeCountOfPeriodsNamesItself() =>
        Bad("expiredVacationPeriods", "termination.R1", Good with { ExpiredVacationPeriods = -1 });
}
