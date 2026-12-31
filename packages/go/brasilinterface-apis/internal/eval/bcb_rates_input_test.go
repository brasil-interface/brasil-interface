package eval_test

import (
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/eval"
)

const (
	testYearMonth = "2026-10"
	testStartDate = "2026-12-01"
	keyYearMonth  = "yearMonth"
	keyStartDate  = "startDate"
	keyModality   = "modality"
	keyPage       = "page"
)

func TestHomeLoanRatesArgReader(t *testing.T) {
	t.Parallel()
	args := []any{map[string]any{keyYearMonth: testYearMonth, keyModality: "Test", keyPage: float64(2)}}
	q, err := eval.ArgHomeLoanRatesQuery(args, 0)
	if err != nil || q.YearMonth != testYearMonth || q.Modality == nil || q.Page == nil || *q.Page != 2 {
		t.Fatalf("unexpected q=%+v err=%v", q, err)
	}
	bad := [][]any{
		{},
		{"nope"},
		{map[string]any{keyExtra: "x"}},
		{map[string]any{keyYearMonth: 1}},
		{map[string]any{keyYearMonth: testYearMonth, keyModality: 1}},
		{map[string]any{keyYearMonth: testYearMonth, keyPage: "2"}},
		{map[string]any{keyYearMonth: testYearMonth, keyPage: 1.5}},
	}
	for _, caseArgs := range bad {
		if _, err := eval.ArgHomeLoanRatesQuery(caseArgs, 0); err == nil {
			t.Fatalf("expected error for home %+v", caseArgs)
		}
	}
}

func TestDailyRatesArgReader(t *testing.T) {
	t.Parallel()
	args := []any{map[string]any{
		keyStartDate: testStartDate, "segment": "PESSOA FÍSICA", keyModality: "Test", keyPage: nil,
	}}
	dq, err := eval.ArgDailyRatesQuery(args, 0)
	if err != nil || dq.StartDate != testStartDate || dq.Segment == nil || dq.Modality == nil || dq.Page != nil {
		t.Fatalf("unexpected dq=%+v err=%v", dq, err)
	}
	bad := [][]any{
		{},
		{"nope"},
		{map[string]any{keyExtra: "x"}},
		{map[string]any{keyStartDate: 1}},
		{map[string]any{keyStartDate: testStartDate, "segment": 1}},
		{map[string]any{keyStartDate: testStartDate, keyModality: 1}},
		{map[string]any{keyStartDate: testStartDate, keyPage: "2"}},
	}
	for _, caseArgs := range bad {
		if _, err := eval.ArgDailyRatesQuery(caseArgs, 0); err == nil {
			t.Fatalf("expected error for daily %+v", caseArgs)
		}
	}
}
