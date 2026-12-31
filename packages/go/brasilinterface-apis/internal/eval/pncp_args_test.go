package eval_test

import "testing"

func TestPncpTenderQueryErrors(t *testing.T) {
	t.Parallel()
	cases := []struct {
		name string
		line string
	}{
		{"missing startDate", `{"fn":"pncp.listTenders","args":[{"endDate":"2026-12-02","modality":6}]}`},
		{"missing endDate", `{"fn":"pncp.listTenders","args":[{"startDate":"2026-12-01","modality":6}]}`},
		{"missing modality", `{"fn":"pncp.listTenders","args":[{"startDate":"2026-12-01","endDate":"2026-12-02"}]}`},
		{
			"bad page",
			`{"fn":"pncp.listTenders","args":[{"startDate":"2026-12-01",` +
				`"endDate":"2026-12-02","modality":6,"page":"x"}]}`,
		},
	}
	for _, tc := range cases {
		resp := answer(t, tc.line)
		if _, ok := resp["error"]; !ok {
			t.Fatalf("%s: want error, got %v", tc.name, resp)
		}
	}
}
