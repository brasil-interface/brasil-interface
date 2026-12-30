// Package legaldeadline tells on which day a deadline in days falls due. GetCivilDueDate follows the CPC and the CLT
// (business days), GetCriminalDueDate and GetUrgentCriminalDueDate the CPP (calendar days), GetAdministrativeDueDate
// Lei 9.784/1999 (calendar days) (legalDeadline.R1 to R14). Dates are ISO strings (C-SIG-10). The holidays come from
// package date.
package legaldeadline

import (
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/date"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// GetCivilDueDateOption configures GetCivilDueDate.
type GetCivilDueDateOption func(*options)

// GetCriminalDueDateOption configures GetCriminalDueDate.
type GetCriminalDueDateOption func(*options)

// GetUrgentCriminalDueDateOption configures GetUrgentCriminalDueDate.
type GetUrgentCriminalDueDateOption func(*options)

// GetAdministrativeDueDateOption configures GetAdministrativeDueDate.
type GetAdministrativeDueDateOption func(*options)

type options struct {
	uf           *string
	federalCourt bool
}

// GetCivilDueDateWithUf also counts the holidays of the UF (R9). Without it only the national ones count.
func GetCivilDueDateWithUf(uf string) GetCivilDueDateOption { return withUf(uf) }

// GetCriminalDueDateWithUf is GetCivilDueDateWithUf for GetCriminalDueDate.
func GetCriminalDueDateWithUf(uf string) GetCriminalDueDateOption { return withUf(uf) }

// GetUrgentCriminalDueDateWithUf is GetCivilDueDateWithUf for GetUrgentCriminalDueDate.
func GetUrgentCriminalDueDateWithUf(uf string) GetUrgentCriminalDueDateOption { return withUf(uf) }

// GetAdministrativeDueDateWithUf is GetCivilDueDateWithUf for GetAdministrativeDueDate.
func GetAdministrativeDueDateWithUf(uf string) GetAdministrativeDueDateOption { return withUf(uf) }

func withUf(uf string) func(*options) {
	return func(o *options) { o.uf = &uf }
}

// GetCivilDueDateWithFederalCourt adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62).
// Default false.
func GetCivilDueDateWithFederalCourt(on bool) GetCivilDueDateOption {
	return func(o *options) { o.federalCourt = on }
}

// GetCriminalDueDateWithFederalCourt is GetCivilDueDateWithFederalCourt for GetCriminalDueDate.
func GetCriminalDueDateWithFederalCourt(on bool) GetCriminalDueDateOption {
	return func(o *options) { o.federalCourt = on }
}

// GetUrgentCriminalDueDateWithFederalCourt is GetCivilDueDateWithFederalCourt for GetUrgentCriminalDueDate.
func GetUrgentCriminalDueDateWithFederalCourt(on bool) GetUrgentCriminalDueDateOption {
	return func(o *options) { o.federalCourt = on }
}

// GetCivilDueDate is the day a deadline in business days falls due, under the CPC and the CLT (R7). startDate is the
// day the notice, the publication or the service is taken as done: it is never counted, and the count starts the day
// after, even when it is not a business day. days is the number of court business days, 1 or more. closedDays lists
// the days without court hours that federal and state law do not set: municipal holidays, optional days off,
// suspensions by a court act. Pass nil or an empty list for none. 20 December to 20 January suspends the count (R8).
// Errors: invalid_input for a bad startDate, invalid_argument for a bad uf, days or closedDays, unsupported for a UF
// whose holidays are on hold, out_of_range for a due day after 9999-12-31.
func GetCivilDueDate(startDate string, days int64, closedDays []string, opts ...GetCivilDueDateOption) (string, error) {
	const fn = "legalDeadline.getCivilDueDate"
	o := norm.Options(opts)
	cal, err := newCalendar(fn, o.uf, true, o.federalCourt)
	if err != nil {
		return "", err
	}
	start, closed, err := read(fn, startDate, days, closedDays)
	if err != nil {
		return "", err
	}
	open := func(day int64) bool { return outsideRecess(day) && cal.business(day) && !closed[day] }
	due, err := nth(fn, start, days, open)
	if err != nil {
		return "", err
	}
	return isoOf(due), nil
}

// GetCriminalDueDate is the day a deadline in calendar days falls due, under the CPP (R8, R10, R11). It starts on the
// first day with court hours after startDate, and a due day without court hours moves to the next one that has them.
// 20 December to 20 January suspends the count. startDate, closedDays and the errors are those of GetCivilDueDate.
func GetCriminalDueDate(
	startDate string, days int64, closedDays []string, opts ...GetCriminalDueDateOption,
) (string, error) {
	const fn = "legalDeadline.getCriminalDueDate"
	return criminalDueDate(fn, startDate, days, closedDays, norm.Options(opts), outsideRecess)
}

// GetUrgentCriminalDueDate is GetCriminalDueDate with no recess: 20 December to 20 January counts as any other day.
// It is for the exceptions of CPP art. 798-A: a defendant in custody, Lei Maria da Penha, and urgent measures.
// startDate, closedDays and the errors are those of GetCivilDueDate.
func GetUrgentCriminalDueDate(
	startDate string, days int64, closedDays []string, opts ...GetUrgentCriminalDueDateOption,
) (string, error) {
	const fn = "legalDeadline.getUrgentCriminalDueDate"
	return criminalDueDate(fn, startDate, days, closedDays, norm.Options(opts), anyDay)
}

// GetAdministrativeDueDate is the day a deadline in calendar days falls due, under Lei 9.784/1999, the federal
// administrative procedure (R12). Nothing suspends it, and a due day that is not a business day moves to the next
// one. startDate, closedDays and the errors are those of GetCivilDueDate.
func GetAdministrativeDueDate(
	startDate string, days int64, closedDays []string, opts ...GetAdministrativeDueDateOption,
) (string, error) {
	const fn = "legalDeadline.getAdministrativeDueDate"
	o := norm.Options(opts)
	cal, err := newCalendar(fn, o.uf, false, false)
	if err != nil {
		return "", err
	}
	start, closed, err := read(fn, startDate, days, closedDays)
	if err != nil {
		return "", err
	}
	last, err := nth(fn, start, days, anyDay)
	if err != nil {
		return "", err
	}
	due, err := nth(fn, last-1, 1, func(day int64) bool { return cal.business(day) && !closed[day] })
	if err != nil {
		return "", err
	}
	return isoOf(due), nil
}

// criminalDueDate is the due day of a deadline in calendar days (R10, R11) for fn. counts says which days count: those
// of the recess are not counted by GetCriminalDueDate, and all of them by GetUrgentCriminalDueDate.
func criminalDueDate(
	fn, startDate string, days int64, closedDays []string, o options, counts func(int64) bool,
) (string, error) {
	cal, err := newCalendar(fn, o.uf, true, o.federalCourt)
	if err != nil {
		return "", err
	}
	start, closed, err := read(fn, startDate, days, closedDays)
	if err != nil {
		return "", err
	}
	open := func(day int64) bool { return counts(day) && cal.business(day) && !closed[day] }
	first, err := nth(fn, start, 1, open)
	if err != nil {
		return "", err
	}
	last, err := nth(fn, first, days-1, counts)
	if err != nil {
		return "", err
	}
	due, err := nth(fn, last-1, 1, open)
	if err != nil {
		return "", err
	}
	return isoOf(due), nil
}

// newCalendar checks the UF (C-NORM-9, then R9) and returns the calendar of the options. A UF whose holidays are on
// hold is unsupported for every date, so reading year 1 is the check: date.GetHolidays fails only for that, which
// makes its errors in the calendar below impossible.
func newCalendar(fn string, uf *string, court, federal bool) (*courtCalendar, error) {
	var scope []date.GetHolidaysOption
	if uf != nil {
		code, err := norm.UF(fn, *uf)
		if err != nil {
			return nil, err
		}
		scope = append(scope, date.GetHolidaysWithUf(code))
	}
	if _, err := date.GetHolidays(1, scope...); err != nil {
		return nil, norm.Fail(
			brasilinterface.KindUnsupported, fn, "", "legalDeadline.R9", "the holidays of this UF are on hold",
		)
	}
	return &courtCalendar{scope: scope, court: court, federal: federal, years: map[int64]map[int64]bool{}}, nil
}

// courtCalendar is the business days of one call: the holidays of the scope, read from date, and with court the
// days that close every court (R5, R6). Each year is read once (DEC-261).
type courtCalendar struct {
	scope   []date.GetHolidaysOption
	court   bool
	federal bool
	years   map[int64]map[int64]bool
}

// business reports Monday to Friday, and not a day that closes the year.
func (c *courtCalendar) business(day int64) bool {
	if w := calendar.Weekday(day); w == 0 || w == 6 {
		return false
	}
	year := calendar.Year(day)
	closed, ok := c.years[year]
	if !ok {
		closed = c.readYear(year)
		c.years[year] = closed
	}
	return !closed[day]
}

// readYear is the set of days that close a year. The years are 1 to 9999 and the UF was checked, so date.GetHolidays
// does not fail, and every date it gives is an ISO date.
func (c *courtCalendar) readYear(year int64) map[int64]bool {
	closed := map[int64]bool{}
	holidays, _ := date.GetHolidays(year, c.scope...)
	for _, h := range holidays {
		d, _ := calendar.Parse(h.Date)
		closed[d] = true
	}
	if c.court {
		for _, d := range courtHolidays(year) {
			closed[d] = true
		}
	}
	if c.federal {
		for _, d := range federalHolidays(year) {
			closed[d] = true
		}
	}
	return closed
}

// courtHolidays are the days that close every court (R5): Carnival Tuesday and 8 December.
func courtHolidays(year int64) []int64 {
	return []int64{calendar.Easter(year) - 47, calendar.Day(year, 12, 8)}
}

// federalHolidays are the days that close the federal and the superior courts too (R6): Carnival Monday, the
// Wednesday of Holy Week to Easter Sunday, 11 August, 1 and 2 November, 1 to 6 January and 20 to 31 December.
func federalHolidays(year int64) []int64 {
	sunday := calendar.Easter(year)
	// 27 days: four fixed, five of Holy Week, six of January and twelve of December.
	days := make([]int64, 0, 27)
	days = append(days, sunday-48, calendar.Day(year, 8, 11), calendar.Day(year, 11, 1), calendar.Day(year, 11, 2))
	for n := range int64(5) {
		days = append(days, sunday-n)
	}
	for d := range int64(6) {
		days = append(days, calendar.Day(year, 1, d+1))
	}
	for d := range int64(12) {
		days = append(days, calendar.Day(year, 12, 20+d))
	}
	return days
}

// lastDay is 9999-12-31, the last day a due day can fall on (C-SIG-10).
var lastDay = calendar.Day(9999, 12, 31)

// read checks days (R2), closedDays (R3) and startDate (R1), in that order. It returns the start day and the set of
// closedDays. The caller's list is not changed.
func read(fn, startDate string, days int64, closedDays []string) (start int64, closed map[int64]bool, err error) {
	if days < 1 {
		return 0, nil, norm.Fail(
			brasilinterface.KindInvalidArgument, fn, "days", "legalDeadline.R2",
			"days must be a whole number, 1 or more",
		)
	}
	closed = make(map[int64]bool, len(closedDays))
	for _, s := range closedDays {
		d, ok := calendar.Parse(s)
		if !ok {
			return 0, nil, norm.Fail(
				brasilinterface.KindInvalidArgument, fn, "closedDays", "legalDeadline.R3",
				"closedDays must be a list of dates",
			)
		}
		closed[d] = true
	}
	start, ok := calendar.Parse(startDate)
	if !ok {
		return 0, nil, norm.Fail(
			brasilinterface.KindInvalidInput, fn, "", "legalDeadline.R1", "the date is not a real day",
		)
	}
	return start, closed, nil
}

// nth is the n-th day after from that counts, or from when n is 0. It is out_of_range (R14) as soon as more days are
// needed than are left up to 9999-12-31, so a huge n answers at once.
func nth(fn string, from, n int64, counts func(int64) bool) (int64, error) {
	day := from
	for left := n; left > 0; {
		day++
		// Each day that counts is at least one day away, so the days left are the days up to 9999-12-31.
		if left > lastDay-day+1 {
			return 0, norm.Fail(
				brasilinterface.KindOutOfRange, fn, "", "legalDeadline.R14", "the due day is after 9999-12-31",
			)
		}
		if counts(day) {
			left--
		}
	}
	return day, nil
}

// anyDay counts every day.
func anyDay(int64) bool { return true }

// outsideRecess reports whether a day is outside 20 December to 20 January, both included (R8).
func outsideRecess(day int64) bool {
	iso, _ := calendar.ISO(day)
	md := iso[5:]
	return md > "01-20" && md < "12-20"
}

// isoOf is the ISO date of a day that nth returned, so it is in range.
func isoOf(day int64) string {
	iso, _ := calendar.ISO(day)
	return iso
}
