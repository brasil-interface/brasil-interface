package rent_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/rent"
)

// rates is twelve months, the first at first and the others at "0.00".
func rates(first string) []string {
	return append([]string{first}, slices.Repeat([]string{"0.00"}, 11)...)
}

// wantAdjustment fails the test unless got is want, with no error.
func wantAdjustment(t *testing.T, got rent.Adjustment, err error, want rent.Adjustment) {
	t.Helper()
	if err != nil || got != want {
		t.Errorf("got %+v, %v; want %+v, nil", got, err, want)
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

func TestAdjustMultipliesTheMonthlyChangesAndRoundsHalfUp(t *testing.T) {
	t.Parallel()
	got, err := rent.Adjust("1000.00", slices.Repeat([]string{"1"}, 12))
	wantAdjustment(t, got, err, rent.Adjustment{Amount: "1126.83", Factor: "1.12682503"})
	got, err = rent.Adjust("1.00", rates("0.5"))
	wantAdjustment(t, got, err, rent.Adjustment{Amount: "1.01", Factor: "1.00500000"})
}

func TestAdjustLowersTheRentWhenTheIndexFalls(t *testing.T) {
	t.Parallel()
	got, err := rent.Adjust("1000.00", rates("-10"))
	wantAdjustment(t, got, err, rent.Adjustment{Amount: "900.00", Factor: "0.90000000"})
}

func TestAdjustChecksTheChangesThenTheAmountThenTheLimit(t *testing.T) {
	t.Parallel()
	_, err := rent.Adjust("x", []string{"x"})
	wantError(t, err, brasilinterface.KindInvalidArgument, "rent.R2")
	_, err = rent.Adjust("x", nil)
	wantError(t, err, brasilinterface.KindInvalidArgument, "rent.R2")
	_, err = rent.Adjust("1.00", rates("-100"))
	wantError(t, err, brasilinterface.KindInvalidArgument, "rent.R2")
	_, err = rent.Adjust("x", []string{})
	wantError(t, err, brasilinterface.KindInvalidArgument, "rent.R3")
	_, err = rent.Adjust("x", rates("0.00"))
	wantError(t, err, brasilinterface.KindInvalidInput, "rent.R1")
	for _, c := range [][2]string{
		{"1000000000000.00", "-50"},
		{"999999999999.99", "0.01"},
	} {
		_, err = rent.Adjust(c[0], rates(c[1]))
		wantError(t, err, brasilinterface.KindOutOfRange, "rent.R8")
	}
}
