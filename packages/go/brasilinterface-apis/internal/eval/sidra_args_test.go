package eval_test

import "testing"

const (
	sidraTable     = "table"
	sidraLevel     = "territoryLevel"
	sidraTerritory = "territory"
	sidraVariable  = "variable"
	sidraAll       = "all"
	sidraPeriod    = "period"
	sidraFilters   = "classifications"
	sidraBad       = "bad"
	sidraCats      = "categories"
)

func TestSidraArgErrors(t *testing.T) {
	t.Parallel()
	cases := []struct {
		name string
		arg  any
		want string
	}{
		{"non-object", sidraBad, keyQuery},
		{"missing-required", map[string]any{}, sidraTable},
		{"non-string-required", map[string]any{sidraTable: 1}, sidraTable},
		{
			"non-list-classifications",
			map[string]any{
				sidraTable: "1612", sidraLevel: "1", sidraTerritory: sidraAll,
				sidraVariable: "214", sidraPeriod: "2023", sidraFilters: sidraBad,
			},
			sidraFilters,
		},
		{
			"non-object-entry",
			map[string]any{
				sidraTable: "1612", sidraLevel: "1", sidraTerritory: sidraAll,
				sidraVariable: "214", sidraPeriod: "2023", sidraFilters: []any{sidraBad},
			},
			sidraFilters,
		},
		{
			"unknown-entry-key",
			map[string]any{
				sidraTable: "1612", sidraLevel: "1", sidraTerritory: sidraAll,
				sidraVariable: "214", sidraPeriod: "2023",
				sidraFilters: []any{map[string]any{"id": "81", sidraCats: sidraAll, keyExtra: "x"}},
			},
			keyExtra,
		},
		{
			"missing-entry-id",
			map[string]any{
				sidraTable: "1612", sidraLevel: "1", sidraTerritory: sidraAll,
				sidraVariable: "214", sidraPeriod: "2023",
				sidraFilters: []any{map[string]any{sidraCats: sidraAll}},
			},
			"id",
		},
		{
			"missing-entry-categories",
			map[string]any{
				sidraTable: "1612", sidraLevel: "1", sidraTerritory: sidraAll,
				sidraVariable: "214", sidraPeriod: "2023",
				sidraFilters: []any{map[string]any{"id": "81"}},
			},
			sidraCats,
		},
	}
	for _, tc := range cases {
		got := answer(t, request(t, "ibgeSidra.query", []any{tc.arg}, ""))
		errMap, ok := got["error"].(map[string]any)
		if !ok || errMap["field"] != tc.want {
			t.Errorf("%s: got %v, want field %s", tc.name, got, tc.want)
		}
	}
}
