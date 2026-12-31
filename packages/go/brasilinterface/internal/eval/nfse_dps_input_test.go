package eval_test

import (
	"bytes"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/eval"
)

func TestNfseDpsInputErrors(t *testing.T) {
	t.Parallel()
	reqs := []string{
		`{"fn":"nfseDps.buildId","args":[]}`,
		`{"fn":"nfseDps.buildId","args":["bad"]}`,
		`{"fn":"nfseDps.buildId","args":[{"extra":"1"}]}`,
		`{"fn":"nfseDps.buildId","args":[{}]}`,
		`{"fn":"nfseDps.buildId","args":[{"municipalityCode":1}]}`,
	}
	for _, req := range reqs {
		var buf bytes.Buffer
		if err := eval.Serve(strings.NewReader(req+"\n"), &buf); err != nil {
			t.Fatalf("Serve(%s) error: %v", req, err)
		}
		out := buf.String()
		if !strings.Contains(out, `"error"`) && !strings.Contains(out, `"crash"`) {
			t.Errorf("Serve(%s) = %s, want error or crash", req, out)
		}
	}
}
