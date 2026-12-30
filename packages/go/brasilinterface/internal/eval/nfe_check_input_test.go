package eval_test

import (
	"bytes"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/eval"
)

func TestNfeCheckInputErrors(t *testing.T) {
	t.Parallel()
	reqs := []string{
		`{"fn":"nfeCheck.check","args":[]}`,
		`{"fn":"nfeCheck.check","args":["bad"]}`,
		`{"fn":"nfeCheck.check","args":[{"extra":1}]}`,
		`{"fn":"nfeCheck.check","args":[{}]}`,
		`{"fn":"nfeCheck.check","args":[{"accessKey":1}]}`,
		`{"fn":"nfeCheck.check","args":[{"accessKey":"a","issuerCnpj":"b","recipientDocument":""}]}`,
		`{"fn":"nfeCheck.check","args":[` +
			`{"accessKey":"a","issuerCnpj":"b","recipientDocument":"","productsTotalCents":"x"}]}`,
		`{"fn":"nfeCheck.checkItem","args":[]}`,
		`{"fn":"nfeCheck.checkItem","args":["bad"]}`,
		`{"fn":"nfeCheck.checkItem","args":[{"extra":1}]}`,
		`{"fn":"nfeCheck.checkItem","args":[{}]}`,
		`{"fn":"nfeCheck.checkItem","args":[{"ncmCode":1}]}`,
		`{"fn":"nfeCheck.checkItem","args":[{"ncmCode":"01012100","cfopCode":"5102",` +
			`"taxSituation":"000","quantity":"1","unitPrice":"1.00","itemTotalCents":"x"}]}`,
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
