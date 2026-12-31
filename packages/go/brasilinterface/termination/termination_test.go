package termination_test

import (
	"errors"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/termination"
)

const (
	ruleInput        = "termination.R1"
	ruleEnum         = "termination.R2"
	fnCalculate      = "termination.calculate"
	typeWithoutCause = "dismissal_without_cause"
	typeResignation  = "resignation"
	modeIndemnified  = "indemnified"
	modeWaived       = "waived"
	fieldTermDate    = "terminationDate"
	amtZero          = "0.00"
	amt1200          = "1200.00"
	amt1500          = "1500.00"
)

func intPtr(n int64) *int64 {
	return &n
}

func strPtr(s string) *string {
	return &s
}

func wantError(t *testing.T, err error, field, rule string) {
	t.Helper()
	var e *brasilinterface.Error
	if !errors.As(err, &e) {
		t.Fatalf("err = %v, want a library error", err)
	}
	kind := brasilinterface.KindInvalidArgument
	if e.Kind != kind || e.Function != fnCalculate || e.Field != field || e.Rule != rule {
		t.Fatalf(
			"error = {%s %s %s %s}, want {%s %s %s %s}",
			e.Kind, e.Function, e.Field, e.Rule, kind, fnCalculate, field, rule,
		)
	}
}

func baseInput() termination.Input {
	return termination.Input{
		GrossSalary:     "3000.00",
		AdmissionDate:   "2024-01-15",
		TerminationDate: "2026-06-15",
		TerminationType: typeWithoutCause,
		NoticeMode:      modeIndemnified,
		FgtsBalance:     strPtr("7200.00"),
	}
}

func TestCalculateSpecCases(t *testing.T) {
	t.Parallel()
	cases := []struct {
		name string
		edit func(*termination.Input)
		want termination.Result
	}{
		{
			name: "dismissal_without_cause_indemnified",
			edit: func(*termination.Input) {},
			want: termination.Result{
				SalaryBalance: amt1500, NoticeDays: 36, NoticePay: "3600.00",
				ThirteenthProportional: "1750.00", ProportionalVacation: amt1500, ProportionalVacationThird: "500.00",
				ExpiredVacation: amtZero, ExpiredVacationThird: amtZero, TotalGross: "8850.00", FgtsFine: "2880.00",
			},
		},
		{
			name: "mutual_agreement_indemnified",
			edit: func(in *termination.Input) { in.TerminationType = "mutual_agreement" },
			want: termination.Result{
				SalaryBalance: amt1500, NoticeDays: 36, NoticePay: "1800.00",
				ThirteenthProportional: "1750.00", ProportionalVacation: amt1500, ProportionalVacationThird: "500.00",
				ExpiredVacation: amtZero, ExpiredVacationThird: amtZero, TotalGross: "7050.00", FgtsFine: "1440.00",
			},
		},
		{
			name: "resignation_worked",
			edit: func(in *termination.Input) { in.TerminationType, in.NoticeMode = typeResignation, "worked" },
			want: termination.Result{
				SalaryBalance: amt1500, NoticeDays: 30, NoticePay: amtZero,
				ThirteenthProportional: amt1500, ProportionalVacation: "1250.00", ProportionalVacationThird: "416.67",
				ExpiredVacation: amtZero, ExpiredVacationThird: amtZero, TotalGross: "4666.67", FgtsFine: amtZero,
			},
		},
		{
			name: "dismissal_for_cause_waived",
			edit: func(in *termination.Input) { in.TerminationType, in.NoticeMode = "dismissal_for_cause", modeWaived },
			want: termination.Result{
				SalaryBalance: amt1500, NoticeDays: 0, NoticePay: amtZero,
				ThirteenthProportional: amtZero, ProportionalVacation: amtZero, ProportionalVacationThird: amtZero,
				ExpiredVacation: amtZero, ExpiredVacationThird: amtZero, TotalGross: amt1500, FgtsFine: amtZero,
			},
		},
	}
	for _, tc := range cases {
		in := baseInput()
		tc.edit(&in)
		got, err := termination.Calculate(&in)
		if err != nil || got != tc.want {
			t.Errorf("%s: got %+v, err %v; want %+v", tc.name, got, err, tc.want)
		}
	}
}

func TestCalculateEdgeCases(t *testing.T) {
	t.Parallel()
	cases := []struct {
		name  string
		in    termination.Input
		check func(termination.Result) bool
	}{
		{
			name: "long_tenure_notice_capped_at_90",
			in: termination.Input{
				GrossSalary: "3000.5", AdmissionDate: "2000-02-29", TerminationDate: "2026-02-10",
				TerminationType: typeWithoutCause, NoticeMode: modeIndemnified,
			},
			check: func(r termination.Result) bool { return r.NoticeDays == 90 },
		},
		{
			name: "jan_before_anniversary_crosses_anniversary",
			in: termination.Input{
				GrossSalary: amt1200, AdmissionDate: "2025-01-20", TerminationDate: "2026-01-10",
				TerminationType: typeWithoutCause, NoticeMode: modeIndemnified,
			},
			check: func(r termination.Result) bool {
				return r.NoticeDays == 30 && r.ProportionalVacation == "1300.00" && r.ThirteenthProportional == "100.00"
			},
		},
		{
			name: "dec_projection_into_jan",
			in: termination.Input{
				GrossSalary: amt1200, AdmissionDate: "2025-01-10", TerminationDate: "2025-12-10",
				TerminationType: typeWithoutCause, NoticeMode: modeIndemnified,
			},
			check: func(r termination.Result) bool {
				return r.NoticeDays == 30 && r.ThirteenthProportional == amt1200 && r.ProportionalVacation == amt1200
			},
		},
		{
			name: "resignation_indemnified_no_notice_pay",
			in: termination.Input{
				GrossSalary: amt1200, AdmissionDate: "2025-01-01", TerminationDate: "2025-06-15",
				TerminationType: typeResignation, NoticeMode: modeIndemnified,
			},
			check: func(r termination.Result) bool { return r.NoticeDays == 30 && r.NoticePay == amtZero },
		},
	}
	for _, tc := range cases {
		got, err := termination.Calculate(&tc.in)
		if err != nil || !tc.check(got) {
			t.Errorf("%s: got %+v, err %v", tc.name, got, err)
		}
	}
}

func TestCalculateFullFebruary(t *testing.T) {
	t.Parallel()
	inNonLeap := termination.Input{
		GrossSalary: amt1200, AdmissionDate: "2023-03-25", TerminationDate: "2025-02-28",
		TerminationType: typeResignation, NoticeMode: modeWaived,
	}
	gotNL, err := termination.Calculate(&inNonLeap)
	if err != nil || gotNL.SalaryBalance != amt1200 || gotNL.ProportionalVacation != "1100.00" {
		t.Errorf("non-leap feb: got %+v, err %v", gotNL, err)
	}
	inLeap := termination.Input{
		GrossSalary: amt1200, AdmissionDate: "2024-02-01", TerminationDate: "2024-02-29",
		TerminationType: typeResignation, NoticeMode: modeWaived,
	}
	gotL, err := termination.Calculate(&inLeap)
	if err != nil || gotL.SalaryBalance != amt1200 {
		t.Errorf("leap feb: got %+v, err %v", gotL, err)
	}
}

func TestCalculateSameMonthAndFraction(t *testing.T) {
	t.Parallel()
	in15 := termination.Input{
		GrossSalary: "3000.00", AdmissionDate: "2025-03-10", TerminationDate: "2025-03-24",
		TerminationType: typeResignation, NoticeMode: modeWaived,
	}
	got15, err := termination.Calculate(&in15)
	if err != nil || got15.SalaryBalance != amt1500 || got15.ThirteenthProportional != "250.00" ||
		got15.ProportionalVacation != "250.00" {
		t.Errorf("15 days: got %+v, err %v", got15, err)
	}
	in14 := termination.Input{
		GrossSalary: amt1200, AdmissionDate: "2025-03-10", TerminationDate: "2025-03-23",
		TerminationType: typeResignation, NoticeMode: modeWaived,
	}
	got14, err := termination.Calculate(&in14)
	if err != nil || got14.SalaryBalance != "560.00" || got14.ThirteenthProportional != amtZero ||
		got14.ProportionalVacation != amtZero {
		t.Errorf("14 days: got %+v, err %v", got14, err)
	}
}

func TestCalculateLeapYearAndExpiredVacation(t *testing.T) {
	t.Parallel()
	in := termination.Input{
		GrossSalary: "2000", AdmissionDate: "2024-02-29", TerminationDate: "2024-04-30",
		TerminationType: typeWithoutCause, NoticeMode: "worked", ExpiredVacationPeriods: intPtr(2),
	}
	got, err := termination.Calculate(&in)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := termination.Result{
		SalaryBalance: "2000.00", NoticeDays: 30, NoticePay: amtZero,
		ThirteenthProportional: "333.33", ProportionalVacation: "333.33", ProportionalVacationThird: "111.11",
		ExpiredVacation: "4000.00", ExpiredVacationThird: "1333.33", TotalGross: "8111.10", FgtsFine: amtZero,
	}
	if got != want {
		t.Errorf("got %+v, want %+v", got, want)
	}
}

func TestCalculateValidation(t *testing.T) {
	t.Parallel()
	_, err := termination.Calculate(nil)
	wantError(t, err, "fields", ruleInput)

	cases := []struct {
		field, rule string
		edit        func(*termination.Input)
	}{
		{"grossSalary", ruleInput, func(i *termination.Input) { i.GrossSalary = "-10.00" }},
		{"grossSalary", ruleInput, func(i *termination.Input) { i.GrossSalary = "10.123" }},
		{"admissionDate", ruleInput, func(i *termination.Input) { i.AdmissionDate = "2024/01/15" }},
		{"admissionDate", ruleInput, func(i *termination.Input) { i.AdmissionDate = "2025-02-29" }},
		{fieldTermDate, ruleInput, func(i *termination.Input) { i.TerminationDate = "bad" }},
		{fieldTermDate, ruleInput, func(i *termination.Input) { i.TerminationDate = "2026-13-01" }},
		{fieldTermDate, ruleInput, func(i *termination.Input) { i.TerminationDate = "2023-01-01" }},
		{"terminationType", ruleEnum, func(i *termination.Input) { i.TerminationType = "unknown" }},
		{"noticeMode", ruleEnum, func(i *termination.Input) { i.NoticeMode = "unknown" }},
		{"expiredVacationPeriods", ruleInput, func(i *termination.Input) { i.ExpiredVacationPeriods = intPtr(-1) }},
		{"fgtsBalance", ruleInput, func(i *termination.Input) { i.FgtsBalance = strPtr("abc") }},
	}

	for _, tc := range cases {
		in := baseInput()
		tc.edit(&in)
		_, err := termination.Calculate(&in)
		wantError(t, err, tc.field, tc.rule)
	}
}
