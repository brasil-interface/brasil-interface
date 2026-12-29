package legaldeadline_test

import (
	"errors"
	"math"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/legaldeadline"
)

// wantDate fails the test unless got is want, with no error.
func wantDate(t *testing.T, got string, err error, want string) {
	t.Helper()
	if err != nil || got != want {
		t.Errorf("got %q, %v; want %q, nil", got, err, want)
	}
}

// wantError fails the test unless err is a library error of kind that names rule.
func wantError(t *testing.T, err error, kind brasilinterface.Kind, rule string) {
	t.Helper()
	var lib *brasilinterface.Error
	if !errors.As(err, &lib) || lib.Kind != kind || lib.Rule != rule {
		t.Errorf("error = %v, want %s %s", err, kind, rule)
	}
}

func TestGetCivilDueDateCountsCourtBusinessDays(t *testing.T) {
	t.Parallel()
	got, err := legaldeadline.GetCivilDueDate("2026-03-02", 15, nil)
	wantDate(t, got, err, "2026-03-23")
	got, err = legaldeadline.GetCivilDueDate("2026-03-02", 15, []string{"2026-03-19", "2026-03-19"})
	wantDate(t, got, err, "2026-03-24")
	got, err = legaldeadline.GetCivilDueDate("2026-07-08", 1, nil, legaldeadline.GetCivilDueDateWithUf("sp"))
	wantDate(t, got, err, "2026-07-10")
	got, err = legaldeadline.GetCivilDueDate("2026-03-02", 15, nil, nil)
	wantDate(t, got, err, "2026-03-23")
}

func TestTheCountIsSuspendedFrom20DecemberTo20January(t *testing.T) {
	t.Parallel()
	got, err := legaldeadline.GetCivilDueDate("2025-12-19", 5, nil)
	wantDate(t, got, err, "2026-01-27")
	got, err = legaldeadline.GetCriminalDueDate("2025-12-17", 5, nil)
	wantDate(t, got, err, "2026-01-23")
	got, err = legaldeadline.GetUrgentCriminalDueDate("2025-12-17", 5, nil)
	wantDate(t, got, err, "2025-12-22")
}

func TestTheFederalCourtsHaveTheirOwnHolidays(t *testing.T) {
	t.Parallel()
	// Carnival Monday, Holy Week, 11 August, 1 and 2 November, 20 December to 6 January.
	for _, c := range []struct{ date, plain, court string }{
		{"2026-02-13", "2026-02-16", "2026-02-18"},
		{"2026-03-31", "2026-04-01", "2026-04-06"},
		{"2026-08-10", "2026-08-11", "2026-08-12"},
		{"2027-10-29", "2027-11-01", "2027-11-03"},
		{"2026-12-18", "2026-12-21", "2027-01-07"},
	} {
		got, err := legaldeadline.GetUrgentCriminalDueDate(c.date, 1, nil)
		wantDate(t, got, err, c.plain)
		got, err = legaldeadline.GetUrgentCriminalDueDate(c.date, 1, nil,
			legaldeadline.GetUrgentCriminalDueDateWithFederalCourt(true))
		wantDate(t, got, err, c.court)
	}
	got, err := legaldeadline.GetCivilDueDate("2026-02-13", 1, nil, legaldeadline.GetCivilDueDateWithFederalCourt(true))
	wantDate(t, got, err, "2026-02-18")
}

func TestADueDayThatIsNotABusinessDayMovesOn(t *testing.T) {
	t.Parallel()
	got, err := legaldeadline.GetCriminalDueDate("2026-03-05", 3, nil)
	wantDate(t, got, err, "2026-03-09")
	got, err = legaldeadline.GetAdministrativeDueDate("2026-04-11", 10, nil)
	wantDate(t, got, err, "2026-04-22")
	got, err = legaldeadline.GetAdministrativeDueDate("2026-03-02", 10, []string{"2026-03-12"})
	wantDate(t, got, err, "2026-03-13")
	got, err = legaldeadline.GetAdministrativeDueDate(
		"2026-07-08", 1, nil, legaldeadline.GetAdministrativeDueDateWithUf("SP"),
	)
	wantDate(t, got, err, "2026-07-10")
}

func TestOptionsDaysClosedDaysAndDateAreCheckedInThatOrder(t *testing.T) {
	t.Parallel()
	civil := legaldeadline.GetCivilDueDate
	criminal := legaldeadline.GetCriminalDueDate
	urgent := legaldeadline.GetUrgentCriminalDueDate
	admin := legaldeadline.GetAdministrativeDueDate
	// The UF comes first, then days, then closedDays, then the date.
	_, err := civil("x", 0, []string{"x"}, legaldeadline.GetCivilDueDateWithUf("XX"))
	wantError(t, err, brasilinterface.KindInvalidArgument, "C-NORM-9")
	_, err = criminal("x", 0, []string{"x"}, legaldeadline.GetCriminalDueDateWithUf("XX"))
	wantError(t, err, brasilinterface.KindInvalidArgument, "C-NORM-9")
	_, err = urgent("x", 0, []string{"x"}, legaldeadline.GetUrgentCriminalDueDateWithUf("XX"))
	wantError(t, err, brasilinterface.KindInvalidArgument, "C-NORM-9")
	_, err = admin("x", 0, []string{"x"}, legaldeadline.GetAdministrativeDueDateWithUf("XX"))
	wantError(t, err, brasilinterface.KindInvalidArgument, "C-NORM-9")
	// ES has its holidays on hold: unsupported for every date.
	_, err = civil("2026-02-02", 1, nil, legaldeadline.GetCivilDueDateWithUf("ES"))
	wantError(t, err, brasilinterface.KindUnsupported, "legalDeadline.R9")
	_, err = criminal("2026-02-02", 1, nil, legaldeadline.GetCriminalDueDateWithUf("ES"))
	wantError(t, err, brasilinterface.KindUnsupported, "legalDeadline.R9")
	_, err = urgent("2026-02-02", 1, nil, legaldeadline.GetUrgentCriminalDueDateWithUf("ES"))
	wantError(t, err, brasilinterface.KindUnsupported, "legalDeadline.R9")
	_, err = admin("2026-02-02", 1, nil, legaldeadline.GetAdministrativeDueDateWithUf("ES"))
	wantError(t, err, brasilinterface.KindUnsupported, "legalDeadline.R9")
	for _, days := range []int64{0, -1} {
		_, err = civil("x", days, nil)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R2")
		_, err = criminal("x", days, nil)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R2")
		_, err = urgent("x", days, nil)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R2")
		_, err = admin("x", days, nil)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R2")
	}
}

// A date that does not exist is no item of closedDays, and the list is checked before the start day.
func TestClosedDaysAndDateAreCheckedInThatOrder(t *testing.T) {
	t.Parallel()
	civil := legaldeadline.GetCivilDueDate
	criminal := legaldeadline.GetCriminalDueDate
	urgent := legaldeadline.GetUrgentCriminalDueDate
	admin := legaldeadline.GetAdministrativeDueDate
	var err error
	for _, closed := range [][]string{{"2026-02-30"}, {"nope"}, {"2026-03-02", ""}} {
		_, err = civil("2026-02-30", 1, closed)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R3")
		_, err = criminal("2026-02-30", 1, closed)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R3")
		_, err = urgent("2026-02-30", 1, closed)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R3")
		_, err = admin("2026-02-30", 1, closed)
		wantError(t, err, brasilinterface.KindInvalidArgument, "legalDeadline.R3")
	}
	// Dates are not trimmed (C-SIG-10).
	for _, start := range []string{"2026-02-30", " 2026-03-02", "2026-3-2", ""} {
		_, err = civil(start, 1, nil)
		wantError(t, err, brasilinterface.KindInvalidInput, "legalDeadline.R1")
		_, err = criminal(start, 1, nil)
		wantError(t, err, brasilinterface.KindInvalidInput, "legalDeadline.R1")
		_, err = urgent(start, 1, nil)
		wantError(t, err, brasilinterface.KindInvalidInput, "legalDeadline.R1")
		_, err = admin(start, 1, nil)
		wantError(t, err, brasilinterface.KindInvalidInput, "legalDeadline.R1")
	}
}

func TestADueDayAfter9999IsOutOfRangeAtOnce(t *testing.T) {
	t.Parallel()
	civil := legaldeadline.GetCivilDueDate
	criminal := legaldeadline.GetCriminalDueDate
	urgent := legaldeadline.GetUrgentCriminalDueDate
	admin := legaldeadline.GetAdministrativeDueDate
	for _, days := range []int64{1, math.MaxInt64} {
		_, err := civil("9999-12-31", days, nil)
		wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
		_, err = criminal("9999-12-31", days, nil)
		wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
		_, err = urgent("9999-12-31", days, nil)
		wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
		_, err = admin("9999-12-31", days, nil)
		wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
	}
	// The criminal count passes its first day, then runs out in the last step, and in the due step.
	_, err := criminal("2026-01-01", math.MaxInt64, nil)
	wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
	_, err = urgent("9999-12-29", 2, []string{"9999-12-31"})
	wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
	_, err = admin("9999-12-29", 2, []string{"9999-12-31"})
	wantError(t, err, brasilinterface.KindOutOfRange, "legalDeadline.R14")
	got, err := admin("9999-12-30", 1, nil)
	wantDate(t, got, err, "9999-12-31")
}

func TestUrgentCriminalErrorsNameTheirOwnFunction(t *testing.T) {
	t.Parallel()
	_, err := legaldeadline.GetUrgentCriminalDueDate("9999-12-31", 1, nil)
	var lib *brasilinterface.Error
	if !errors.As(err, &lib) || lib.Function != "legalDeadline.getUrgentCriminalDueDate" {
		t.Errorf("error = %v, want legalDeadline.getUrgentCriminalDueDate", err)
	}
}
