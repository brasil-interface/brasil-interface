package eval_test

import (
	"fmt"
	"testing"
)

const (
	keyYear   = "year"
	keyEntity = "entityCode"
	keyPeriod = "period"
	keyPower  = "power"
	keyAnnex  = "annex"
	keyStmt   = "statementType"
	keyExtra  = "extra"
	ruleR4    = "siconfi.R4"
	fnGetRreo = "siconfi.getRreo"
	fnGetRgf  = "siconfi.getRgf"
)

func TestSiconfiBadAndNullOptions(t *testing.T) {
	t.Parallel()
	cases := []struct {
		fn   string
		body map[string]any
		want map[string]any
	}{
		{
			fnGetRreo,
			map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 35, keyAnnex: 1},
			apiError(fnGetRreo, keyAnnex, "siconfi.R7", "field is not a string"),
		},
		{
			fnGetRreo,
			map[string]any{keyYear: 0, keyPeriod: 1, keyEntity: 35, keyAnnex: nil, keyStmt: "standard"},
			apiError(fnGetRreo, keyYear, ruleR4, "year must be between 1 and 9999"),
		},
		{
			fnGetRreo,
			map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 35, keyExtra: 1},
			apiError(fnGetRreo, keyExtra, "C-OPT-1", "unknown field"),
		},
		{
			fnGetRreo,
			map[string]any{keyPeriod: 1, keyEntity: 35},
			apiError(fnGetRreo, keyYear, ruleR4, "missing field"),
		},
		{
			fnGetRreo,
			map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 35, keyStmt: "bad"},
			apiError(fnGetRreo, keyStmt, ruleR4, "invalid statementType"),
		},
		{
			fnGetRgf,
			map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 35},
			apiError(fnGetRgf, keyPower, "siconfi.R5", "missing field"),
		},
		{
			fnGetRgf,
			map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 35, keyPower: 1},
			apiError(fnGetRgf, keyPower, "siconfi.R5", "field is not a string"),
		},
	}
	for _, tc := range cases {
		got := answer(t, request(t, tc.fn, []any{tc.body}, ""))
		if fmt.Sprint(got) != fmt.Sprint(tc.want) {
			t.Errorf("%s %v = %v; want %v", tc.fn, tc.body, got, tc.want)
		}
	}
}
