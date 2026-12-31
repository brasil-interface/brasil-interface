using System.Globalization;
using System.Numerics;
using System.Text.RegularExpressions;

namespace BrasilInterface;

/// <summary>Input fields for <see cref="Termination.Calculate(TerminationInput?)"/>. Optional fields may be null.</summary>
public sealed record TerminationInput
{
    /// <summary>Gross monthly salary as a non-negative decimal string with up to 2 decimal places (termination.R1).</summary>
    public required string GrossSalary { get; init; }

    /// <summary>Admission date in ISO <c>YYYY-MM-DD</c> format (termination.R1).</summary>
    public required string AdmissionDate { get; init; }

    /// <summary>Termination date in ISO <c>YYYY-MM-DD</c> format, on or after <see cref="AdmissionDate"/> (termination.R1).</summary>
    public required string TerminationDate { get; init; }

    /// <summary>One of <c>dismissal_without_cause</c>, <c>dismissal_for_cause</c>, <c>resignation</c>, or <c>mutual_agreement</c> (termination.R2).</summary>
    public required string TerminationType { get; init; }

    /// <summary>One of <c>worked</c>, <c>indemnified</c>, or <c>waived</c> (termination.R2).</summary>
    public required string NoticeMode { get; init; }

    /// <summary>Number of expired vacation periods; null means 0 (termination.R1, R6).</summary>
    public long? ExpiredVacationPeriods { get; init; }

    /// <summary>FGTS balance as a non-negative decimal string with up to 2 decimal places; null means 0.00 (termination.R1, R7).</summary>
    public string? FgtsBalance { get; init; }
}

/// <summary>Itemized result of <see cref="Termination.Calculate(TerminationInput?)"/> (calculation aid only, not legal advice).</summary>
public sealed record TerminationResult(
    string SalaryBalance,
    long NoticeDays,
    string NoticePay,
    string ThirteenthProportional,
    string ProportionalVacation,
    string ProportionalVacationThird,
    string ExpiredVacation,
    string ExpiredVacationThird,
    string TotalGross,
    string FgtsFine);

/// <summary>Itemized CLT termination pay calculation aid for four settled contract endings (termination.R1 to R7).</summary>
public static class Termination
{
    private const string Fn = "termination.calculate";

    private static readonly Regex DecimalPattern = new(@"\A(?:0|[1-9][0-9]{0,14})(?:\.[0-9]{1,2})?\z", RegexOptions.CultureInvariant);
    private static readonly Regex DatePattern = new(@"\A([0-9]{4})-([0-9]{2})-([0-9]{2})\z", RegexOptions.CultureInvariant);

    private static readonly HashSet<string> TerminationTypes = new(StringComparer.Ordinal)
    {
        "dismissal_without_cause",
        "dismissal_for_cause",
        "resignation",
        "mutual_agreement",
    };

    private static readonly HashSet<string> NoticeModes = new(StringComparer.Ordinal)
    {
        "worked",
        "indemnified",
        "waived",
    };

    private readonly record struct Ymd(int Year, int Month, int Day);

    /// <summary>Computes itemized CLT termination pay components (calculation aid only, not legal advice).</summary>
    public static TerminationResult Calculate(TerminationInput? fields)
    {
        if (fields is null)
        {
            throw BrasilInterfaceException.BadArgument(Fn, "fields", "termination.R1", "fields must be a record");
        }

        BigInteger gross = ParseCents(fields.GrossSalary, "grossSalary");
        Ymd adm = ParseDate(fields.AdmissionDate, "admissionDate");
        Ymd term = ParseDate(fields.TerminationDate, "terminationDate");
        if (ToEpochDays(term) < ToEpochDays(adm))
        {
            throw BrasilInterfaceException.BadArgument(Fn, "terminationDate", "termination.R1", "terminationDate must be on or after admissionDate");
        }

        if (fields.TerminationType is null || !TerminationTypes.Contains(fields.TerminationType))
        {
            throw BrasilInterfaceException.BadArgument(Fn, "terminationType", "termination.R2", "invalid terminationType");
        }

        if (fields.NoticeMode is null || !NoticeModes.Contains(fields.NoticeMode))
        {
            throw BrasilInterfaceException.BadArgument(Fn, "noticeMode", "termination.R2", "invalid noticeMode");
        }

        long expiredPeriods = fields.ExpiredVacationPeriods ?? 0;
        if (expiredPeriods < 0)
        {
            throw BrasilInterfaceException.BadArgument(Fn, "expiredVacationPeriods", "termination.R1", "expiredVacationPeriods must be a non-negative integer");
        }

        BigInteger fgtsBalance = fields.FgtsBalance is null ? BigInteger.Zero : ParseCents(fields.FgtsBalance, "fgtsBalance");

        bool sameMonth = adm.Year == term.Year && adm.Month == term.Month;
        int daysWorked = term.Day == DaysInMonth(term.Year, term.Month) && (!sameMonth || adm.Day == 1)
            ? 30
            : sameMonth
                ? Math.Min(term.Day - adm.Day + 1, 30)
                : Math.Min(term.Day, 30);
        BigInteger salaryBalance = DivHalfUp(gross * daysWorked, 30);

        int yrs = CompletedYears(adm, term);
        long noticeDays = fields.TerminationType switch
        {
            "dismissal_without_cause" or "mutual_agreement" => Math.Min(90, 30 + (3L * yrs)),
            "resignation" => 30,
            _ => 0,
        };

        BigInteger noticePay = BigInteger.Zero;
        Ymd effEnd = term;
        if (fields.NoticeMode == "indemnified")
        {
            if (fields.TerminationType == "dismissal_without_cause")
            {
                noticePay = DivHalfUp(gross * noticeDays, 30);
                effEnd = AddDays(term, noticeDays);
            }
            else if (fields.TerminationType == "mutual_agreement")
            {
                noticePay = DivHalfUp(gross * noticeDays, 60);
                effEnd = AddDays(term, noticeDays);
            }
        }

        BigInteger thirteenth = BigInteger.Zero;
        BigInteger propVac = BigInteger.Zero;
        if (fields.TerminationType != "dismissal_for_cause")
        {
            thirteenth = ComputeThirteenth(gross, adm, term, effEnd);
            propVac = ComputeProportionalVacation(gross, adm, term, effEnd);
        }

        BigInteger propVacThird = DivHalfUp(propVac, 3);
        BigInteger expVac = gross * expiredPeriods;
        BigInteger expVacThird = DivHalfUp(expVac, 3);
        BigInteger totalGross = salaryBalance + noticePay + thirteenth + propVac + propVacThird + expVac + expVacThird;

        BigInteger fgtsFine = fields.TerminationType switch
        {
            "dismissal_without_cause" => DivHalfUp(fgtsBalance * 40, 100),
            "mutual_agreement" => DivHalfUp(fgtsBalance * 20, 100),
            _ => BigInteger.Zero,
        };

        return new TerminationResult(
            FormatCents(salaryBalance),
            noticeDays,
            FormatCents(noticePay),
            FormatCents(thirteenth),
            FormatCents(propVac),
            FormatCents(propVacThird),
            FormatCents(expVac),
            FormatCents(expVacThird),
            FormatCents(totalGross),
            FormatCents(fgtsFine));
    }

    private static BigInteger ComputeThirteenth(BigInteger gross, Ymd adm, Ymd term, Ymd effEnd)
    {
        var jan1 = new Ymd(term.Year, 1, 1);
        Ymd start13 = ToEpochDays(adm) > ToEpochDays(jan1) ? adm : jan1;
        int avos13 = 0;
        int startYm = (start13.Year * 12) + start13.Month - 1;
        int endYm = (effEnd.Year * 12) + effEnd.Month - 1;
        for (int ym = startYm; ym <= endYm; ym++)
        {
            int y = ym / 12;
            int m = (ym % 12) + 1;
            Ymd mStart = ym == startYm ? start13 : new Ymd(y, m, 1);
            Ymd mEnd = ym == endYm ? effEnd : new Ymd(y, m, DaysInMonth(y, m));
            if (ToEpochDays(mEnd) - ToEpochDays(mStart) + 1 >= 15)
            {
                avos13++;
            }
        }

        return DivHalfUp(gross * avos13, 12);
    }

    private static BigInteger ComputeProportionalVacation(BigInteger gross, Ymd adm, Ymd term, Ymd effEnd)
    {
        int yearsAtTerm = CompletedYears(adm, term);
        int yearsAtEnd = CompletedYears(adm, effEnd);
        Ymd anniv = AddYearsClamped(adm, yearsAtEnd);
        int months = ((effEnd.Year - anniv.Year) * 12) + (effEnd.Month - anniv.Month);
        if (effEnd.Day < anniv.Day)
        {
            months--;
        }

        int totalMonths = anniv.Month - 1 + months;
        int ny = anniv.Year + (totalMonths / 12);
        int nm = (totalMonths % 12) + 1;
        int nd = Math.Min(anniv.Day, DaysInMonth(ny, nm));
        long remDays = ToEpochDays(effEnd) - ToEpochDays(new Ymd(ny, nm, nd)) + 1;
        int avosVac = ((yearsAtEnd - yearsAtTerm) * 12) + months + (remDays >= 15 ? 1 : 0);
        return DivHalfUp(gross * avosVac, 12);
    }

    private static bool IsLeap(int year) => (year % 4 == 0 && year % 100 != 0) || year % 400 == 0;

    private static int DaysInMonth(int year, int month) => month switch
    {
        2 => IsLeap(year) ? 29 : 28,
        4 or 6 or 9 or 11 => 30,
        _ => 31,
    };

    private static Ymd ParseDate(string? value, string field)
    {
        if (value is null)
        {
            throw BrasilInterfaceException.BadArgument(Fn, field, "termination.R1", $"{field} must be an ISO date YYYY-MM-DD");
        }

        Match match = DatePattern.Match(value);
        if (!match.Success)
        {
            throw BrasilInterfaceException.BadArgument(Fn, field, "termination.R1", $"{field} must be an ISO date YYYY-MM-DD");
        }

        int year = int.Parse(match.Groups[1].ValueSpan, CultureInfo.InvariantCulture);
        int month = int.Parse(match.Groups[2].ValueSpan, CultureInfo.InvariantCulture);
        int day = int.Parse(match.Groups[3].ValueSpan, CultureInfo.InvariantCulture);
        if (year < 1 || month < 1 || month > 12 || day < 1 || day > DaysInMonth(year, month))
        {
            throw BrasilInterfaceException.BadArgument(Fn, field, "termination.R1", $"{field} is not a valid calendar date");
        }

        return new Ymd(year, month, day);
    }

    // Howard Hinnant's civil/days algorithms: exact proleptic Gregorian math, including years > 9999 after notice projection.
    private static long ToEpochDays(Ymd date)
    {
        long y = date.Year - (date.Month <= 2 ? 1 : 0);
        long era = y / 400;
        long yoe = y - (era * 400);
        long doy = (((153 * (date.Month + (date.Month > 2 ? -3 : 9))) + 2) / 5) + date.Day - 1;
        long doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy;
        return (era * 146097) + doe - 719468;
    }

    private static Ymd FromEpochDays(long days)
    {
        long z = days + 719468;
        long era = z / 146097;
        long doe = z - (era * 146097);
        long yoe = (doe - (doe / 1460) + (doe / 36524) - (doe / 146096)) / 365;
        long y = yoe + (era * 400);
        long doy = doe - ((365 * yoe) + (yoe / 4) - (yoe / 100));
        long mp = ((5 * doy) + 2) / 153;
        int d = (int)(doy - (((153 * mp) + 2) / 5) + 1);
        int m = (int)(mp < 10 ? mp + 3 : mp - 9);
        return new Ymd((int)(y + (m <= 2 ? 1 : 0)), m, d);
    }

    private static Ymd AddDays(Ymd date, long days) => FromEpochDays(ToEpochDays(date) + days);

    private static int CompletedYears(Ymd adm, Ymd end)
    {
        int years = end.Year - adm.Year;
        if (end.Month < adm.Month || (end.Month == adm.Month && end.Day < adm.Day))
        {
            years--;
        }

        return Math.Max(0, years);
    }

    private static Ymd AddYearsClamped(Ymd date, int years)
    {
        int year = date.Year + years;
        int maxDay = DaysInMonth(year, date.Month);
        return new Ymd(year, date.Month, Math.Min(date.Day, maxDay));
    }

    private static BigInteger ParseCents(string? value, string field)
    {
        if (value is null || !DecimalPattern.IsMatch(value))
        {
            throw BrasilInterfaceException.BadArgument(
                Fn,
                field,
                "termination.R1",
                $"{field} must be a non-negative decimal with at most 2 decimal places");
        }

        int dot = value.IndexOf('.', StringComparison.Ordinal);
        if (dot < 0)
        {
            return BigInteger.Parse(value, CultureInfo.InvariantCulture) * 100;
        }

        BigInteger intPart = BigInteger.Parse(value.AsSpan(0, dot), CultureInfo.InvariantCulture);
        ReadOnlySpan<char> frac = value.AsSpan(dot + 1);
        BigInteger fracPart = frac.Length == 1
            ? BigInteger.Parse(frac, CultureInfo.InvariantCulture) * 10
            : BigInteger.Parse(frac, CultureInfo.InvariantCulture);
        return (intPart * 100) + fracPart;
    }

    private static string FormatCents(BigInteger cents)
    {
        BigInteger intPart = BigInteger.DivRem(cents, 100, out BigInteger fracPart);
        return string.Create(CultureInfo.InvariantCulture, $"{intPart}.{(int)fracPart:D2}");
    }

    private static BigInteger DivHalfUp(BigInteger num, BigInteger den) => (num + (den / 2)) / den;
}
