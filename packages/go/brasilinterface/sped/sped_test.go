package sped_test

import (
	"errors"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/sped"
)

const (
	codeBadFraming           = "bad_framing"
	msgMissingOpening        = "first line must be register 0000"
	msgBadFraming            = "line must start and end with '|'"
	codeMissingOpening       = "missing_opening"
	codeMissingRegisterCount = "missing_register_count"
)

func TestCheckStructureValid(t *testing.T) {
	t.Parallel()
	content := "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\n" +
		"|9900|0000|1|\n" +
		"|9900|9900|4|\n" +
		"|9900|9990|1|\n" +
		"|9900|9999|1|\n" +
		"|9990|6|\n" +
		"|9999|7|\n"

	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if !got.Valid || got.LineCount != 7 || got.Issues == nil || len(got.Issues) != 0 {
		t.Errorf("got %#v; want valid=true, lineCount=7, empty non-nil issues", got)
	}
}

func TestCheckStructureCRLFAndNoTrailingNewline(t *testing.T) {
	t.Parallel()
	content := "|0000|018|0|29022024|29022024|EMPRESA|\r\n" +
		"|9990|2|\r\n" +
		"|9999|3|"

	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if !got.Valid || got.LineCount != 3 || len(got.Issues) != 0 {
		t.Errorf("got %#v; want valid=true, lineCount=3, no issues", got)
	}
}

func TestCheckStructureEmptyInput(t *testing.T) {
	t.Parallel()
	for _, value := range []string{"", "   \t\r\n  "} {
		_, err := sped.CheckStructure(value)
		var e *brasilinterface.Error
		if !errors.As(err, &e) || e.Kind != brasilinterface.KindInvalidInput ||
			e.Function != "sped.checkStructure" || e.Rule != "sped.R1" {
			t.Errorf("CheckStructure(%q): got %v, want invalid_input sped.R1", value, err)
		}
	}
}

func TestCheckStructureFramingAndRegister(t *testing.T) {
	t.Parallel()
	content := "0000|bad|\n" +
		"|ab12|badreg|\n" +
		"|\n" +
		"|9999|4|\n"

	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := []sped.Issue{
		{Line: 1, Register: "", Code: codeBadFraming, Message: msgBadFraming},
		{Line: 2, Register: "ab12", Code: "bad_register", Message: "invalid register code: ab12"},
		{Line: 3, Register: "", Code: codeBadFraming, Message: msgBadFraming},
		{Line: 1, Register: "9999", Code: codeMissingOpening, Message: msgMissingOpening},
	}
	assertIssues(t, got, 4, want)
}

func TestCheckStructureMissingOpeningAndClosing(t *testing.T) {
	t.Parallel()
	content := "|0100|CONTADOR|\n" +
		"|0150|EMPRESA|\n"

	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := []sped.Issue{
		{Line: 1, Register: "0100", Code: codeMissingOpening, Message: msgMissingOpening},
		{Line: 2, Register: "0150", Code: "missing_closing", Message: "last line must be register 9999"},
	}
	assertIssues(t, got, 2, want)
}

func TestCheckStructureAllLinesInvalid(t *testing.T) {
	t.Parallel()
	got, err := sped.CheckStructure("invalid")
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := []sped.Issue{
		{Line: 1, Register: "", Code: codeBadFraming, Message: msgBadFraming},
		{Line: 1, Register: "", Code: codeMissingOpening, Message: msgMissingOpening},
		{Line: 1, Register: "", Code: "missing_closing", Message: "last line must be register 9999"},
	}
	assertIssues(t, got, 1, want)
}

func TestCheckStructureCountsAndDates(t *testing.T) {
	t.Parallel()
	content := "|0000|018|0|29022026|01032026|EMPRESA|\n" +
		"|9900|0000|abc|\n" +
		"|9990|99999999999999999999999999|\n" +
		"|9999|9|\n"

	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := []sped.Issue{
		{Line: 1, Register: "0000", Code: "invalid_date_range", Message: "invalid DT_INI or DT_FIN date"},
		{
			Line:     2,
			Register: "9900",
			Code:     "register_count_mismatch",
			Message:  "register 0000 count mismatch: declared abc, actual 1",
		},
		{
			Line:     3,
			Register: "9990",
			Code:     "block9_count_mismatch",
			Message:  "block 9 count mismatch: declared 99999999999999999999999999, actual 3",
		},
		{Line: 4, Register: "9999", Code: "line_count_mismatch", Message: "line count mismatch: declared 9, actual 4"},
		{Line: 0, Register: "9900", Code: codeMissingRegisterCount, Message: "missing 9900 count for register 9900"},
		{Line: 0, Register: "9990", Code: codeMissingRegisterCount, Message: "missing 9900 count for register 9990"},
		{Line: 0, Register: "9999", Code: codeMissingRegisterCount, Message: "missing 9900 count for register 9999"},
	}
	assertIssues(t, got, 4, want)
}

func TestCheckStructureBlockClosersAndDuplicate9900(t *testing.T) {
	t.Parallel()
	content := "|0000|018|0|01062026|30062026|EMPRESA|\n" +
		"|C990|2|\n" +
		"|9900|0000|1|\n" +
		"|9900|0000|2|\n" +
		"|9900|9900|4|\n" +
		"|9900|9999|1|\n" +
		"|9999|7|\n"

	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := []sped.Issue{
		{
			Line:     2,
			Register: "C990",
			Code:     "block_count_mismatch",
			Message:  "block C count mismatch: declared 2, actual 1",
		},
		{
			Line:     4,
			Register: "9900",
			Code:     "duplicate_register_count",
			Message:  "duplicate 9900 count for register 0000",
		},
		{
			Line:     4,
			Register: "9900",
			Code:     "register_count_mismatch",
			Message:  "register 0000 count mismatch: declared 2, actual 1",
		},
		{Line: 0, Register: "C990", Code: codeMissingRegisterCount, Message: "missing 9900 count for register C990"},
	}
	assertIssues(t, got, 7, want)
}

func TestCheckStructureDateRangeReversedAndNonDateIgnored(t *testing.T) {
	t.Parallel()
	content := "|0000|018|0|30062026|01062026|EMPRESA|\n|9999|2|\n"
	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	assertIssues(t, got, 2, []sped.Issue{
		{Line: 1, Register: "0000", Code: "invalid_date_range", Message: "DT_INI is after DT_FIN"},
	})

	// Dates with non-8-digit format are ignored by R7.
	short := "|0000|018|0|2026-06|30062026|EMPRESA|\n|9999|2|\n"
	got, err = sped.CheckStructure(short)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if !got.Valid || len(got.Issues) != 0 {
		t.Errorf("got %#v; want valid=true, no issues", got)
	}
}

func TestCheckStructureShortLine0000AndAlnumRegister(t *testing.T) {
	t.Parallel()
	content := "|0000|\n|C100|1|\n|9999|3|\n"
	got, err := sped.CheckStructure(content)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if !got.Valid || got.LineCount != 3 || len(got.Issues) != 0 {
		t.Errorf("got %#v; want valid=true, lineCount=3, no issues", got)
	}
}

func TestCheckStructure30DayMonthsAndCenturyLeap(t *testing.T) {
	t.Parallel()
	// 31 April is invalid; 29 Feb 2000 is valid (divisible by 400).
	for _, tc := range []struct {
		dtIni string
		dtFin string
		valid bool
	}{
		{"01042026", "31042026", false},
		{"29021900", "01031900", false},
		{"29022000", "01032000", true},
		{"01010000", "02010000", false},
		{"01132026", "02132026", false},
		{"00012026", "02012026", false},
	} {
		content := "|0000|018|0|" + tc.dtIni + "|" + tc.dtFin + "|\n|9999|2|\n"
		got, err := sped.CheckStructure(content)
		if err != nil {
			t.Fatalf("unexpected error for %s..%s: %v", tc.dtIni, tc.dtFin, err)
		}
		if got.Valid != tc.valid {
			t.Errorf("%s..%s: valid=%v, want %v (issues=%v)", tc.dtIni, tc.dtFin, got.Valid, tc.valid, got.Issues)
		}
	}
}

func assertIssues(t *testing.T, got sped.CheckResult, lineCount int, want []sped.Issue) {
	t.Helper()
	if got.Valid || got.LineCount != lineCount {
		t.Fatalf("got valid=%v lineCount=%d, want valid=false lineCount=%d (issues=%#v)",
			got.Valid, got.LineCount, lineCount, got.Issues)
	}
	if len(got.Issues) != len(want) {
		t.Fatalf("got %d issues %#v, want %d %#v", len(got.Issues), got.Issues, len(want), want)
	}
	for i := range want {
		if got.Issues[i] != want[i] {
			t.Errorf("issue[%d] = %#v, want %#v", i, got.Issues[i], want[i])
		}
	}
}

func TestCheckStructureShortRegister(t *testing.T) {
	t.Parallel()
	res, err := sped.CheckStructure("|0000|018|0|01062026|30062026|EMP|\n|000|x|\n|9999|3|\n")
	if err != nil || res.Valid {
		t.Fatalf("expected invalid result, got %+v, %v", res, err)
	}
}
