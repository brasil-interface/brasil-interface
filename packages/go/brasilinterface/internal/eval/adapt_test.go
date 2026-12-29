package eval_test

import (
	"slices"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/eval"
)

// A value that is not a whole number reads as -1, the marker no function takes (DEC-336).
func TestArgIntReadsANonWholeValueAsMinusOne(t *testing.T) {
	t.Parallel()
	for _, v := range []any{1.5, "7", nil, true} {
		got, err := eval.ArgInt([]any{v}, 0)
		if err != nil || got != -1 {
			t.Errorf("argInt(%v) = %d, %v; want -1, nil", v, got, err)
		}
	}
	got, err := eval.ArgInt([]any{float64(7)}, 0)
	if err != nil || got != 7 {
		t.Errorf("argInt(7) = %d, %v; want 7, nil", got, err)
	}
}

// A list of text is read from argument i, and an empty list is no items.
func TestArgStringsReadsAListOfText(t *testing.T) {
	t.Parallel()
	got, err := eval.ArgStrings([]any{"unused", []any{day, "2026-03-19"}}, 1, "closedDays", "legalDeadline.R3")
	if err != nil || !slices.Equal(got, []string{day, "2026-03-19"}) {
		t.Errorf("argStrings(list) = %q, %v; want the two dates, nil", got, err)
	}
	got, err = eval.ArgStrings([]any{[]any{}}, 0, "closedDays", "legalDeadline.R3")
	if err != nil || len(got) != 0 {
		t.Errorf("argStrings(empty list) = %q, %v; want no items, nil", got, err)
	}
}

// Anything that is not a list of text breaks the rule of the caller, and gives no list.
func TestArgStringsRefusesWhatIsNotAListOfText(t *testing.T) {
	t.Parallel()
	for _, v := range []any{nil, day, 1.0, true, map[string]any{}, []any{day, 1.0}, []any{nil}} {
		got, err := eval.ArgStrings([]any{v}, 0, "closedDays", "legalDeadline.R3")
		if err == nil || got != nil {
			t.Errorf("argStrings(%v) = %q, %v; want an error and no list", v, got, err)
		}
	}
}

// A missing argument is a plain error, not a rule.
func TestArgStringsNeedsItsArgument(t *testing.T) {
	t.Parallel()
	if _, err := eval.ArgStrings([]any{}, 0, "closedDays", "legalDeadline.R3"); err == nil {
		t.Error("argStrings(missing argument) returned no error")
	}
}

// day is a date that is in a list of closedDays.
const day = "2026-03-02"
