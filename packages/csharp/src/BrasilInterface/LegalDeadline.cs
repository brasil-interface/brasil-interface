namespace BrasilInterface;

/// <summary>Due days of legal deadlines: the CPC and the CLT (business days), the CPP and Lei 9.784/1999 (calendar days) (legalDeadline.R1 to R14).</summary>
public static class LegalDeadline
{
    /// <summary>Options of <see cref="GetCivilDueDate(string?, long, IReadOnlyList{string}?, GetCivilDueDateOptions?)"/>.</summary>
    public sealed record GetCivilDueDateOptions
    {
        /// <summary>A UF code, e.g. "SP". Adds that UF's holidays to the national ones. Null for national holidays only.</summary>
        public string? Uf { get; init; }

        /// <summary>Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). False by default.</summary>
        public bool FederalCourt { get; init; }
    }

    /// <summary>Options of <see cref="GetCriminalDueDate(string?, long, IReadOnlyList{string}?, GetCriminalDueDateOptions?)"/>.</summary>
    public sealed record GetCriminalDueDateOptions
    {
        /// <summary>A UF code, e.g. "SP". Adds that UF's holidays to the national ones. Null for national holidays only.</summary>
        public string? Uf { get; init; }

        /// <summary>Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). False by default.</summary>
        public bool FederalCourt { get; init; }
    }

    /// <summary>Options of <see cref="GetUrgentCriminalDueDate(string?, long, IReadOnlyList{string}?, GetUrgentCriminalDueDateOptions?)"/>.</summary>
    public sealed record GetUrgentCriminalDueDateOptions
    {
        /// <summary>A UF code, e.g. "SP". Adds that UF's holidays to the national ones. Null for national holidays only.</summary>
        public string? Uf { get; init; }

        /// <summary>Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62). False by default.</summary>
        public bool FederalCourt { get; init; }
    }

    /// <summary>Options of <see cref="GetAdministrativeDueDate(string?, long, IReadOnlyList{string}?, GetAdministrativeDueDateOptions?)"/>.</summary>
    public sealed record GetAdministrativeDueDateOptions
    {
        /// <summary>A UF code, e.g. "SP". Adds that UF's holidays to the national ones. Null for national holidays only.</summary>
        public string? Uf { get; init; }
    }

    /// <summary>
    /// The due day of a deadline in business days, under the CPC and the CLT (legalDeadline.R7). The start day <paramref name="date"/>
    /// is not counted, and 20 December to 20 January suspends the count. <paramref name="closedDays"/> lists the days without court
    /// hours that federal and state law do not set: municipal holidays, optional days off, suspensions. Pass an empty list for none.
    /// Throws <see cref="BrasilInterfaceException"/>: invalid_input for a bad date, invalid_argument for bad days, closedDays or
    /// options, unsupported for a UF whose holidays are on hold, out_of_range past 9999-12-31.
    /// </summary>
    public static string GetCivilDueDate(string? date, long days, IReadOnlyList<string>? closedDays) =>
        GetCivilDueDate(date, days, closedDays, new GetCivilDueDateOptions());

    /// <summary>The due day of a civil deadline under the options. See <see cref="GetCivilDueDate(string?, long, IReadOnlyList{string}?)"/>.</summary>
    public static string GetCivilDueDate(string? date, long days, IReadOnlyList<string>? closedDays, GetCivilDueDateOptions? options)
    {
        const string fn = "legalDeadline.getCivilDueDate";
        options ??= new GetCivilDueDateOptions();
        BrDate.BusinessDays calendar = CourtCalendar(fn, options.Uf, options.FederalCourt);
        (long start, HashSet<long> closed) = Read(fn, date, days, closedDays);
        bool Open(long day) => OutsideRecess(day) && calendar.IsBusiness(day) && !closed.Contains(day);
        return IsoDate.Of(Nth(fn, start, days, Open));
    }

    /// <summary>
    /// The due day of a deadline in calendar days, under the CPP (legalDeadline.R8, R10, R11). It starts on the first day with court hours
    /// after <paramref name="date"/>, and a due day without court hours moves to the next one that has them. 20 December to 20 January
    /// suspends the count. <paramref name="closedDays"/> and the errors are those of
    /// <see cref="GetCivilDueDate(string?, long, IReadOnlyList{string}?)"/>.
    /// </summary>
    public static string GetCriminalDueDate(string? date, long days, IReadOnlyList<string>? closedDays) =>
        GetCriminalDueDate(date, days, closedDays, new GetCriminalDueDateOptions());

    /// <summary>The due day of a criminal deadline under the options. See <see cref="GetCriminalDueDate(string?, long, IReadOnlyList{string}?)"/>.</summary>
    public static string GetCriminalDueDate(string? date, long days, IReadOnlyList<string>? closedDays, GetCriminalDueDateOptions? options)
    {
        options ??= new GetCriminalDueDateOptions();
        return CriminalDueDate("legalDeadline.getCriminalDueDate", date, days, closedDays, options.Uf, options.FederalCourt, recess: true);
    }

    /// <summary>
    /// The due day of an urgent criminal deadline, under CPP art. 798-A (legalDeadline.R8, R10, R11): a defendant in custody, Lei Maria da
    /// Penha, and urgent measures. It counts as <see cref="GetCriminalDueDate(string?, long, IReadOnlyList{string}?)"/> does, but 20 December
    /// to 20 January does not suspend it. <paramref name="closedDays"/> and the errors are those of
    /// <see cref="GetCivilDueDate(string?, long, IReadOnlyList{string}?)"/>.
    /// </summary>
    public static string GetUrgentCriminalDueDate(string? date, long days, IReadOnlyList<string>? closedDays) =>
        GetUrgentCriminalDueDate(date, days, closedDays, new GetUrgentCriminalDueDateOptions());

    /// <summary>The due day of an urgent criminal deadline under the options. See <see cref="GetUrgentCriminalDueDate(string?, long, IReadOnlyList{string}?)"/>.</summary>
    public static string GetUrgentCriminalDueDate(string? date, long days, IReadOnlyList<string>? closedDays, GetUrgentCriminalDueDateOptions? options)
    {
        options ??= new GetUrgentCriminalDueDateOptions();
        return CriminalDueDate("legalDeadline.getUrgentCriminalDueDate", date, days, closedDays, options.Uf, options.FederalCourt, recess: false);
    }

    /// <summary>The criminal count (R10, R11), with or without the year-end recess (R8). Both criminal functions share it.</summary>
    private static string CriminalDueDate(string fn, string? date, long days, IReadOnlyList<string>? closedDays, string? uf, bool federal, bool recess)
    {
        BrDate.BusinessDays calendar = CourtCalendar(fn, uf, federal);
        (long start, HashSet<long> closed) = Read(fn, date, days, closedDays);
        bool Counts(long day) => !recess || OutsideRecess(day);
        bool Open(long day) => Counts(day) && calendar.IsBusiness(day) && !closed.Contains(day);
        long last = Nth(fn, Nth(fn, start, 1, Open), days - 1, Counts);
        return IsoDate.Of(Nth(fn, last - 1, 1, Open));
    }

    /// <summary>
    /// The due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative procedure (legalDeadline.R12).
    /// Nothing suspends it, and a due day that is not a business day moves to the next one. <paramref name="closedDays"/> and the errors
    /// are those of <see cref="GetCivilDueDate(string?, long, IReadOnlyList{string}?)"/>.
    /// </summary>
    public static string GetAdministrativeDueDate(string? date, long days, IReadOnlyList<string>? closedDays) =>
        GetAdministrativeDueDate(date, days, closedDays, new GetAdministrativeDueDateOptions());

    /// <summary>The due day of an administrative deadline under the options. See <see cref="GetAdministrativeDueDate(string?, long, IReadOnlyList{string}?)"/>.</summary>
    public static string GetAdministrativeDueDate(string? date, long days, IReadOnlyList<string>? closedDays, GetAdministrativeDueDateOptions? options)
    {
        const string fn = "legalDeadline.getAdministrativeDueDate";
        options ??= new GetAdministrativeDueDateOptions();
        var calendar = new BrDate.BusinessDays(BrDate.RowsFor(fn, options.Uf, "legalDeadline.R9"));
        (long start, HashSet<long> closed) = Read(fn, date, days, closedDays);
        long last = Nth(fn, start, days, _ => true);
        return IsoDate.Of(Nth(fn, last - 1, 1, day => calendar.IsBusiness(day) && !closed.Contains(day)));
    }

    /// <summary>The court business days of the options (R5, R6, R9), before closedDays.</summary>
    private static BrDate.BusinessDays CourtCalendar(string fn, string? uf, bool federal) =>
        new(BrDate.RowsFor(fn, uf, "legalDeadline.R9"), year => CourtHolidays(year, federal));

    /// <summary>The days of a year that close every court (R5) and, with <paramref name="federal"/>, the federal and superior courts too (R6).</summary>
    private static List<long> CourtHolidays(long year, bool federal)
    {
        long sunday = BrDate.Easter(year);
        var days = new List<long> { sunday - 47, IsoDate.DayOf(year, 12, 8) };
        if (federal)
        {
            days.Add(sunday - 48);
            days.Add(IsoDate.DayOf(year, 8, 11));
            days.Add(IsoDate.DayOf(year, 11, 1));
            days.Add(IsoDate.DayOf(year, 11, 2));
            for (long n = 0; n <= 4; n++)
            {
                days.Add(sunday - n);
            }

            for (int d = 1; d <= 6; d++)
            {
                days.Add(IsoDate.DayOf(year, 1, d));
            }

            for (int d = 20; d <= 31; d++)
            {
                days.Add(IsoDate.DayOf(year, 12, d));
            }
        }

        return days;
    }

    /// <summary>Whether a day is outside 20 December to 20 January (R8).</summary>
    private static bool OutsideRecess(long day)
    {
        string monthDay = IsoDate.Of(day)[5..];
        return string.CompareOrdinal(monthDay, "01-20") > 0 && string.CompareOrdinal(monthDay, "12-20") < 0;
    }

    /// <summary>The count, the start day and the closed days, checked in that order (R2, R3, then R1).</summary>
    private static (long Start, HashSet<long> Closed) Read(string fn, string? date, long days, IReadOnlyList<string>? closedDays)
    {
        if (days < 1)
        {
            throw BrasilInterfaceException.BadArgument(fn, "days", "legalDeadline.R2", "days must be a whole number, 1 or more");
        }

        if (closedDays is null)
        {
            throw BadClosedDays(fn);
        }

        var closed = new HashSet<long>();
        foreach (string item in closedDays)
        {
            closed.Add(IsoDate.ParseDay(item) ?? throw BadClosedDays(fn));
        }

        long start = IsoDate.ParseDay(date) ?? throw new BrasilInterfaceException(ErrorKind.InvalidInput, fn, "legalDeadline.R1", $"{fn}: the date is not a real day");
        return (start, closed);
    }

    private static BrasilInterfaceException BadClosedDays(string fn) =>
        BrasilInterfaceException.BadArgument(fn, "closedDays", "legalDeadline.R3", "closedDays must be a list of dates");

    /// <summary>The n-th day after <paramref name="from"/> that counts, or <paramref name="from"/> when n is 0 (R14 past 9999-12-31).</summary>
    private static long Nth(string fn, long from, long n, Func<long, bool> counts)
    {
        long last = IsoDate.DayOf(9999, 12, 31);
        long day = from;
        // A count longer than the days left throws at once, so a huge n never loops.
        for (long left = n; left > 0;)
        {
            day++;
            if (left > last - day + 1)
            {
                throw new BrasilInterfaceException(ErrorKind.OutOfRange, fn, "legalDeadline.R14", $"{fn}: the due day is after 9999-12-31");
            }

            if (counts(day))
            {
                left--;
            }
        }

        return day;
    }
}
