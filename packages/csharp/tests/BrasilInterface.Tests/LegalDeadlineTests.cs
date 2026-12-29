using Xunit;

namespace BrasilInterface.Tests;

/// <summary>legalDeadline: the due day under each law, the holidays it adds, and the raise for each bad input (R1 to R14).</summary>
public class LegalDeadlineTests
{
    private static readonly Func<string?, long, IReadOnlyList<string>?, string>[] All =
    [
        (date, days, closed) => LegalDeadline.GetCivilDueDate(date, days, closed),
        (date, days, closed) => LegalDeadline.GetCriminalDueDate(date, days, closed),
        (date, days, closed) => LegalDeadline.GetUrgentCriminalDueDate(date, days, closed),
        (date, days, closed) => LegalDeadline.GetAdministrativeDueDate(date, days, closed),
    ];

    private static BrasilInterfaceException Thrown(Func<string> call) => Assert.Throws<BrasilInterfaceException>(call);

    [Fact]
    public void CountsCourtBusinessDaysInACivilDeadline()
    {
        Assert.Equal("2026-03-23", LegalDeadline.GetCivilDueDate("2026-03-02", 15, []));
        Assert.Equal("2026-03-24", LegalDeadline.GetCivilDueDate("2026-03-02", 15, ["2026-03-19", "2026-03-19"]));
        Assert.Equal("2026-07-10", LegalDeadline.GetCivilDueDate("2026-07-08", 1, [], new LegalDeadline.GetCivilDueDateOptions { Uf = "SP" }));
        Assert.Equal("2026-02-18", LegalDeadline.GetCivilDueDate("2026-02-16", 1, []));
        Assert.Equal("2026-12-09", LegalDeadline.GetCivilDueDate("2026-12-07", 1, []));
    }

    [Fact]
    public void NullOptionsAreTheDefaults()
    {
        Assert.Equal("2026-03-23", LegalDeadline.GetCivilDueDate("2026-03-02", 15, [], null));
        Assert.Equal("2026-01-23", LegalDeadline.GetCriminalDueDate("2025-12-17", 5, [], null));
        Assert.Equal("2025-12-22", LegalDeadline.GetUrgentCriminalDueDate("2025-12-17", 5, [], null));
        Assert.Equal("2026-04-22", LegalDeadline.GetAdministrativeDueDate("2026-04-11", 10, [], null));
    }

    [Fact]
    public void SuspendsTheCountFrom20DecemberTo20January()
    {
        Assert.Equal("2026-01-27", LegalDeadline.GetCivilDueDate("2025-12-19", 5, []));
        Assert.Equal("2026-01-23", LegalDeadline.GetCriminalDueDate("2025-12-17", 5, []));
        Assert.Equal("2025-12-22", LegalDeadline.GetUrgentCriminalDueDate("2025-12-17", 5, []));
    }

    [Fact]
    public void AddsTheHolidaysOfTheFederalCourts()
    {
        // Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
        var federal = new LegalDeadline.GetUrgentCriminalDueDateOptions { FederalCourt = true };
        foreach (var (date, plain, court) in new[]
        {
            ("2026-02-13", "2026-02-16", "2026-02-18"),
            ("2026-03-31", "2026-04-01", "2026-04-06"),
            ("2026-08-10", "2026-08-11", "2026-08-12"),
            ("2027-10-29", "2027-11-01", "2027-11-03"),
            ("2026-12-18", "2026-12-21", "2027-01-07"),
        })
        {
            Assert.Equal(plain, LegalDeadline.GetUrgentCriminalDueDate(date, 1, []));
            Assert.Equal(court, LegalDeadline.GetUrgentCriminalDueDate(date, 1, [], federal));
        }
    }

    [Fact]
    public void MovesACriminalOrAdministrativeDueDayThatIsNotABusinessDay()
    {
        Assert.Equal("2026-03-09", LegalDeadline.GetCriminalDueDate("2026-03-05", 3, []));
        Assert.Equal("2026-03-13", LegalDeadline.GetCriminalDueDate("2026-03-06", 5, []));
        Assert.Equal("2026-04-22", LegalDeadline.GetAdministrativeDueDate("2026-04-11", 10, []));
        Assert.Equal("2026-03-13", LegalDeadline.GetAdministrativeDueDate("2026-03-02", 10, ["2026-03-12"]));
    }

    [Fact]
    public void ChecksTheDaysClosedDaysAndDateInThatOrder()
    {
        foreach (var call in All)
        {
            foreach (long days in new long[] { 0, -1 })
            {
                var e = Assert.Throws<BrasilInterfaceException>(() => call("x", days, null));
                Assert.Equal(ErrorKind.InvalidArgument, e.Kind);
                Assert.Equal("legalDeadline.R2", e.Rule);
                Assert.Equal("days", e.Field);
            }

            Assert.Equal("legalDeadline.R3", Assert.Throws<BrasilInterfaceException>(() => call("x", 1, null)).Rule);
            Assert.Equal("legalDeadline.R3", Assert.Throws<BrasilInterfaceException>(() => call("2026-02-30", 1, null)).Rule);
            Assert.Equal("legalDeadline.R3", Assert.Throws<BrasilInterfaceException>(() => call("2026-03-02", 1, ["2026-02-30"])).Rule);
            Assert.Equal("legalDeadline.R3", Assert.Throws<BrasilInterfaceException>(() => call("2026-03-02", 1, ["2026-03-19", "nope"])).Rule);

            var e1 = Assert.Throws<BrasilInterfaceException>(() => call("2026-02-30", 1, []));
            Assert.Equal(ErrorKind.InvalidInput, e1.Kind);
            Assert.Equal("legalDeadline.R1", e1.Rule);
            Assert.Equal("legalDeadline.R1", Assert.Throws<BrasilInterfaceException>(() => call(null, 1, [])).Rule);
        }
    }

    [Fact]
    public void ReadsTheUfBeforeTheCountAndRefusesAUfOnHold()
    {
        Assert.Equal("C-NORM-9", Thrown(() => LegalDeadline.GetCivilDueDate("x", 0, null, new LegalDeadline.GetCivilDueDateOptions { Uf = "XX" })).Rule);
        Assert.Equal("C-NORM-9", Thrown(() => LegalDeadline.GetCriminalDueDate("x", 0, null, new LegalDeadline.GetCriminalDueDateOptions { Uf = "XX" })).Rule);
        Assert.Equal("C-NORM-9", Thrown(() => LegalDeadline.GetAdministrativeDueDate("x", 0, null, new LegalDeadline.GetAdministrativeDueDateOptions { Uf = "XX" })).Rule);

        var onHold = Thrown(() => LegalDeadline.GetCivilDueDate("x", 1, [], new LegalDeadline.GetCivilDueDateOptions { Uf = "ES" }));
        Assert.Equal(ErrorKind.Unsupported, onHold.Kind);
        Assert.Equal("legalDeadline.R9", onHold.Rule);
        Assert.Equal("legalDeadline.R9", Thrown(() => LegalDeadline.GetCriminalDueDate("x", 1, [], new LegalDeadline.GetCriminalDueDateOptions { Uf = "ES" })).Rule);
        Assert.Equal("legalDeadline.R9", Thrown(() => LegalDeadline.GetAdministrativeDueDate("x", 1, [], new LegalDeadline.GetAdministrativeDueDateOptions { Uf = "ES" })).Rule);
    }

    [Fact]
    public void ErrorsOfTheUrgentFunctionNameTheUrgentFunction()
    {
        var uf = new LegalDeadline.GetUrgentCriminalDueDateOptions { Uf = "XX" };
        Assert.Equal("legalDeadline.getUrgentCriminalDueDate", Thrown(() => LegalDeadline.GetUrgentCriminalDueDate("x", 0, null, uf)).Function);
        Assert.Equal("legalDeadline.getUrgentCriminalDueDate", Thrown(() => LegalDeadline.GetUrgentCriminalDueDate("2026-02-30", 1, [])).Function);
    }

    [Fact]
    public void RefusesADueDayAfter9999AtOnceForAHugeCount()
    {
        foreach (var call in All)
        {
            foreach (long days in new long[] { 1, long.MaxValue })
            {
                var e = Assert.Throws<BrasilInterfaceException>(() => call("9999-12-31", days, []));
                Assert.Equal(ErrorKind.OutOfRange, e.Kind);
                Assert.Equal("legalDeadline.R14", e.Rule);
            }
        }

        Assert.Equal("9999-12-31", LegalDeadline.GetAdministrativeDueDate("9999-12-30", 1, []));
    }
}
