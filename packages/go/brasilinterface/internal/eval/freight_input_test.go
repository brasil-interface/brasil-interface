package eval_test

import (
	"bytes"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/eval"
)

func TestFreightInput(t *testing.T) {
	t.Parallel()
	const trip = `"date":"2026-10-15","table":"A","cargo":"granel_solido"`
	for args, want := range map[string]string{
		``:                  `"crash"`,
		`"bad"`:             `"field":"fields"`,
		`{"axels":7}`:       `"field":"axels"`,
		`{"date":20261015}`: `"kind":"invalid_input"`,
		`{` + trip + `,"axles":"7","distanceKm":"300"}`:                    `"field":"axles"`,
		`{` + trip + `,"axles":7,"distanceKm":300}`:                        `"field":"distanceKm"`,
		`{` + trip + `,"axles":7,"distanceKm":"300","emptyReturnKm":300}`:  `"field":"emptyReturnKm"`,
		`{` + trip + `,"axles":7,"distanceKm":"300","emptyReturnKm":null}`: `"floor":"3289.82"`,
	} {
		var buf bytes.Buffer
		req := `{"fn":"freight.calculate","args":[` + args + `]}` + "\n"
		if err := eval.Serve(strings.NewReader(req), &buf); err != nil {
			t.Fatalf("Serve(%s) error: %v", req, err)
		}
		if out := buf.String(); !strings.Contains(out, want) {
			t.Errorf("Serve(%s) = %s, want %s", req, out, want)
		}
	}
}
