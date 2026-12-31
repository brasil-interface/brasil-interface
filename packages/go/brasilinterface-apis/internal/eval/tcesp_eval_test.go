package eval_test

import (
	"testing"
)

func TestTceSpEvalErrors(t *testing.T) {
	t.Parallel()
	const (
		fn     = "tceSp.listRevenues"
		rQuery = "tceSp.R2"
		muKey  = "municipality"
		yKey   = "year"
		mKey   = "month"
	)
	cases := []struct {
		name  string
		line  string
		field string
		rule  string
	}{
		{"non object", request(t, fn, []any{"bad"}, ""), keyQuery, rQuery},
		{"unknown key", request(t, fn, []any{map[string]any{keyExtra: 1}}, ""), keyExtra, "C-OPT-1"},
		{
			"bad municipality",
			request(t, fn, []any{map[string]any{muKey: 1, yKey: 2024, mKey: 1}}, ""),
			muKey,
			rQuery,
		},
		{
			"bad year",
			request(t, fn, []any{map[string]any{muKey: tceSpSlug, yKey: 2024.5, mKey: 1}}, ""),
			yKey,
			rQuery,
		},
		{
			"bad month",
			request(t, fn, []any{map[string]any{muKey: tceSpSlug, yKey: 2024, mKey: "1"}}, ""),
			mKey,
			rQuery,
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			got := answer(t, tc.line)
			errObj, ok := got["error"].(map[string]any)
			if !ok || errObj["field"] != tc.field || errObj["rule"] != tc.rule {
				t.Fatalf("got %v, want field=%s rule=%s", got, tc.field, tc.rule)
			}
		})
	}
}
