using Xunit;

namespace BrasilInterface.Tests;

/// <summary>termination: itemized CLT termination pay, notice projection, rounding, optional fields, and errors.</summary>
public class TerminationTests
{
    private static readonly TerminationInput BaseInput = new()
    {
        GrossSalary = "3000.00",
        AdmissionDate = "2024-01-15",
        TerminationDate = "2026-06-15",
        TerminationType = "dismissal_without_cause",
        NoticeMode = "indemnified",
        FgtsBalance = "7200.00",
    };

    private static BrasilInterfaceException Thrown(Action action) => Assert.Throws<BrasilInterfaceException>(action);

    [Fact]
    public void DismissalWithoutCauseIndemnifiedProjectsNotice()
    {
        TerminationResult result = Termination.Calculate(BaseInput);
        Assert.Equal(
            new TerminationResult("1500.00", 36, "3600.00", "1750.00", "1500.00", "500.00", "0.00", "0.00", "8850.00", "2880.00"),
            result);
    }

    [Fact]
    public void MutualAgreementIndemnifiedPaysHalfNoticeAndTwentyPercentFine()
    {
        TerminationResult result = Termination.Calculate(BaseInput with { TerminationType = "mutual_agreement" });
        Assert.Equal(
            new TerminationResult("1500.00", 36, "1800.00", "1750.00", "1500.00", "500.00", "0.00", "0.00", "7050.00", "1440.00"),
            result);
    }

    [Fact]
    public void ResignationWorkedDoesNotPayOrProjectNotice()
    {
        TerminationResult result = Termination.Calculate(BaseInput with
        {
            TerminationType = "resignation",
            NoticeMode = "worked",
        });
        Assert.Equal(
            new TerminationResult("1500.00", 30, "0.00", "1500.00", "1250.00", "416.67", "0.00", "0.00", "4666.67", "0.00"),
            result);
    }

    [Fact]
    public void DismissalForCausePaysOnlySalaryBalanceAndExpiredVacation()
    {
        TerminationResult result = Termination.Calculate(BaseInput with
        {
            TerminationType = "dismissal_for_cause",
            NoticeMode = "waived",
            ExpiredVacationPeriods = 1,
        });
        Assert.Equal(
            new TerminationResult("1500.00", 0, "0.00", "0.00", "0.00", "0.00", "3000.00", "1000.00", "5500.00", "0.00"),
            result);
    }

    [Fact]
    public void NoticeDaysCapAtNinetyAndOptionalFieldsDefaultToZero()
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000",
            AdmissionDate = "2000-01-01",
            TerminationDate = "2026-01-31",
            TerminationType = "dismissal_without_cause",
            NoticeMode = "worked",
        });
        Assert.Equal(90, result.NoticeDays);
        Assert.Equal("3000.00", result.SalaryBalance);
        Assert.Equal("0.00", result.NoticePay);
        Assert.Equal("0.00", result.ExpiredVacation);
        Assert.Equal("0.00", result.FgtsFine);
    }

    [Fact]
    public void SingleFractionDigitAndLeapDayAdmissionAreHandled()
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.5",
            AdmissionDate = "2024-02-29",
            TerminationDate = "2025-02-28",
            TerminationType = "resignation",
            NoticeMode = "waived",
            FgtsBalance = "100.1",
        });
        Assert.Equal(30, result.NoticeDays);
        Assert.Equal("3000.50", result.SalaryBalance);
        Assert.Equal("500.08", result.ThirteenthProportional);
        Assert.Equal("3000.50", result.ProportionalVacation);
        Assert.Equal("1000.17", result.ProportionalVacationThird);
        Assert.Equal("0.00", result.FgtsFine);
    }

    [Fact]
    public void ProjectionPastYear9999DoesNotThrow()
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "9999-12-01",
            TerminationDate = "9999-12-31",
            TerminationType = "dismissal_without_cause",
            NoticeMode = "indemnified",
        });
        Assert.Equal(30, result.NoticeDays);
        Assert.Equal("3000.00", result.NoticePay);
        Assert.Equal("3000.00", result.SalaryBalance);
    }

    [Fact]
    public void NullRecordAndInvalidDatesFailWithR1()
    {
        BrasilInterfaceException nullErr = Thrown(() => Termination.Calculate(null));
        Assert.Equal(ErrorKind.InvalidArgument, nullErr.Kind);
        Assert.Equal("termination.calculate", nullErr.Function);
        Assert.Equal("termination.R1", nullErr.Rule);
        Assert.Equal("fields", nullErr.Field);

        BrasilInterfaceException orderErr = Thrown(() => Termination.Calculate(BaseInput with
        {
            AdmissionDate = "2026-06-15",
            TerminationDate = "2024-01-15",
        }));
        Assert.Equal(ErrorKind.InvalidArgument, orderErr.Kind);
        Assert.Equal("termination.R1", orderErr.Rule);
        Assert.Equal("terminationDate", orderErr.Field);
    }

    [Theory]
    [InlineData("grossSalary", "-1.00", "termination.R1")]
    [InlineData("grossSalary", "01.00", "termination.R1")]
    [InlineData("grossSalary", "1.234", "termination.R1")]
    [InlineData("grossSalary", "1000000000000000", "termination.R1")]
    [InlineData("grossSalary", "", "termination.R1")]
    [InlineData("admissionDate", "2024-02-30", "termination.R1")]
    [InlineData("admissionDate", "0000-01-01", "termination.R1")]
    [InlineData("admissionDate", "2024/01/01", "termination.R1")]
    [InlineData("admissionDate", "2024-01-01\n", "termination.R1")]
    [InlineData("terminationDate", "2026-13-01", "termination.R1")]
    [InlineData("terminationType", "other", "termination.R2")]
    [InlineData("noticeMode", "other", "termination.R2")]
    [InlineData("fgtsBalance", "-10.00", "termination.R1")]
    public void InvalidFieldsNameTheirRuleAndField(string field, string value, string rule)
    {
        TerminationInput input = field switch
        {
            "grossSalary" => BaseInput with { GrossSalary = value },
            "admissionDate" => BaseInput with { AdmissionDate = value },
            "terminationDate" => BaseInput with { TerminationDate = value },
            "terminationType" => BaseInput with { TerminationType = value },
            "noticeMode" => BaseInput with { NoticeMode = value },
            _ => BaseInput with { FgtsBalance = value },
        };

        BrasilInterfaceException err = Thrown(() => Termination.Calculate(input));
        Assert.Equal(ErrorKind.InvalidArgument, err.Kind);
        Assert.Equal("termination.calculate", err.Function);
        Assert.Equal(rule, err.Rule);
        Assert.Equal(field, err.Field);
    }

    [Fact]
    public void NegativeExpiredVacationPeriodsFailsWithR1()
    {
        BrasilInterfaceException err = Thrown(() => Termination.Calculate(BaseInput with { ExpiredVacationPeriods = -1 }));
        Assert.Equal(ErrorKind.InvalidArgument, err.Kind);
        Assert.Equal("termination.R1", err.Rule);
        Assert.Equal("expiredVacationPeriods", err.Field);
    }

    [Theory]
    [InlineData("2025-01-14", "0.00", "0.00")] // 14 inclusive days: below 15-day threshold
    [InlineData("2025-01-15", "250.00", "83.33")] // 15 inclusive days: counts as 1/12
    public void ProportionalVacationUsesInclusiveDays(string termDate, string expectedVac, string expectedThird)
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2025-01-01",
            TerminationDate = termDate,
            TerminationType = "resignation",
            NoticeMode = "waived",
        });
        Assert.Equal(expectedVac, result.ProportionalVacation);
        Assert.Equal(expectedThird, result.ProportionalVacationThird);
    }

    [Fact]
    public void SameMonthAdmissionAndTerminationCountsInclusiveDays()
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2026-06-10",
            TerminationDate = "2026-06-19",
            TerminationType = "dismissal_for_cause",
            NoticeMode = "waived",
        });
        Assert.Equal("1000.00", result.SalaryBalance);
        Assert.Equal("1000.00", result.TotalGross);
    }

    [Fact]
    public void CrossYearNoticeProjectionCountsMonthsFromTermYear()
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2025-01-01",
            TerminationDate = "2025-12-20",
            TerminationType = "dismissal_without_cause",
            NoticeMode = "indemnified",
        });
        // 30 days projects to 2026-01-19: 12 months in 2025 + 1 month in 2026 = 13/12.
        Assert.Equal("3250.00", result.ThirteenthProportional);
        Assert.Equal("3250.00", result.ProportionalVacation);
        Assert.Equal("1083.33", result.ProportionalVacationThird);
    }

    [Fact]
    public void NoticeProjectionCrossingAnniversaryAddsTwelveMonths()
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2024-01-20",
            TerminationDate = "2026-01-10",
            TerminationType = "dismissal_without_cause",
            NoticeMode = "indemnified",
        });
        // yearsAtTerm=1, noticeDays=33, effEnd=2026-02-12 (yearsAtEnd=2, +24 inclusive days -> 12+1=13/12).
        Assert.Equal(33, result.NoticeDays);
        Assert.Equal("3250.00", result.ProportionalVacation);
        Assert.Equal("1083.33", result.ProportionalVacationThird);
    }

    [Theory]
    [InlineData("2025-02-01", "2025-02-28", "3000.00")] // full non-leap February from day 1
    [InlineData("2024-02-01", "2024-02-29", "3000.00")] // full leap February from day 1
    [InlineData("2025-02-02", "2025-02-28", "2700.00")] // partial same-month February
    public void FebruarySalaryBalanceTreatsFullMonthAsThirtyDays(string admDate, string termDate, string expectedBalance)
    {
        TerminationResult result = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = admDate,
            TerminationDate = termDate,
            TerminationType = "dismissal_for_cause",
            NoticeMode = "waived",
        });
        Assert.Equal(expectedBalance, result.SalaryBalance);
        Assert.Equal("0.00", result.ExpiredVacationThird);
    }

    [Fact]
    public void CoversNullFieldsAndCenturyLeapYears()
    {
        TerminationResult r = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "1900-02-28",
            TerminationDate = "2000-02-29",
            TerminationType = "resignation",
            NoticeMode = "worked",
        });
        Assert.Equal("3000.00", r.SalaryBalance);

        TerminationResult resignIndem = Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2024-01-15",
            TerminationDate = "2026-06-15",
            TerminationType = "resignation",
            NoticeMode = "indemnified",
        });
        Assert.Equal("0.00", resignIndem.NoticePay);

        foreach (string badDate in new[] { "0000-01-01", "2026-00-01", "2026-13-01", "2026-01-00" })
        {
            Assert.Throws<BrasilInterfaceException>(() => Termination.Calculate(new TerminationInput
            {
                GrossSalary = "3000.00",
                AdmissionDate = badDate,
                TerminationDate = "2026-06-15",
                TerminationType = "resignation",
                NoticeMode = "worked",
            }));
        }

        Assert.Throws<BrasilInterfaceException>(() => Termination.Calculate(new TerminationInput
        {
            GrossSalary = null!,
            AdmissionDate = "2024-01-15",
            TerminationDate = "2026-06-15",
            TerminationType = "resignation",
            NoticeMode = "worked",
        }));
        Assert.Throws<BrasilInterfaceException>(() => Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = null!,
            TerminationDate = "2026-06-15",
            TerminationType = "resignation",
            NoticeMode = "worked",
        }));
        Assert.Throws<BrasilInterfaceException>(() => Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2024-01-15",
            TerminationDate = "2026-06-15",
            TerminationType = null!,
            NoticeMode = "worked",
        }));
        Assert.Throws<BrasilInterfaceException>(() => Termination.Calculate(new TerminationInput
        {
            GrossSalary = "3000.00",
            AdmissionDate = "2024-01-15",
            TerminationDate = "2026-06-15",
            TerminationType = "resignation",
            NoticeMode = null!,
        }));
    }
}
