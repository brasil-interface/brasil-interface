package aneel_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/aneel"
)

const sampleQuery = "energia"

func TestValidationBeforeNetwork(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	badOpt := apis.WithTimeout(0)

	if _, err := aneel.ListTariffFlags(ctx, 0, badOpt); err == nil {
		t.Fatal("want error for bad option")
	}
	if _, err := aneel.ListTariffFlags(ctx, 0); err == nil {
		t.Fatal("want error for page 0")
	}
	if _, err := aneel.SearchDatasets(ctx, aneel.DatasetSearchQuery{Query: sampleQuery}, badOpt); err == nil {
		t.Fatal("want error for bad option")
	}
	if _, err := aneel.SearchDatasets(ctx, aneel.DatasetSearchQuery{Query: strings.Repeat("a", 257)}); err == nil {
		t.Fatal("want error for long query")
	}
	if _, err := aneel.SearchDatasets(ctx, aneel.DatasetSearchQuery{Query: string([]byte{0xff})}); err == nil {
		t.Fatal("want error for invalid utf8")
	}
	if _, err := aneel.SearchDatasets(ctx, aneel.DatasetSearchQuery{Query: "   "}); err == nil {
		t.Fatal("want error for empty query")
	}
	zero := int64(0)
	if _, err := aneel.SearchDatasets(ctx, aneel.DatasetSearchQuery{Query: sampleQuery, Page: &zero}); err == nil {
		t.Fatal("want error for page 0")
	}
}

func TestEnvelopeAndErrorCases(t *testing.T) {
	t.Parallel()
	var status int
	var body string
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(s.Close)
	ctx := context.Background()
	opt := apis.WithBaseUrl(s.URL)

	badFlagRow := `{"success":true,"result":{"total":1,"records":[{"_id":1,` +
		`"DatGeracaoConjuntoDados":"2026-02-30","DatCompetencia":"2026-01-01",` +
		`"NomBandeiraAcionada":"Verde","VlrAdicionalBandeira":",00"}]}}`
	badOrgRow := `{"success":true,"result":{"count":1,"results":[{"id":"1","name":"a",` +
		`"title":"b","notes":null,"organization":"x","num_resources":0,` +
		`"metadata_modified":null,"license_title":null}]}}`
	cases := []struct {
		name   string
		status int
		body   string
		flags  bool
	}{
		{"flags 404", 404, `{}`, true},
		{"flags bad json", 200, `not-json`, true},
		{"flags success false", 200, `{"success":false,"result":{}}`, true},
		{"flags bad result", 200, `{"success":true,"result":[]}`, true},
		{"flags bad total", 200, `{"success":true,"result":{"total":-1,"records":[]}}`, true},
		{"flags bad records", 200, `{"success":true,"result":{"total":0,"records":{}}}`, true},
		{"flags bad row", 200, badFlagRow, true},
		{"datasets 404", 404, `{}`, false},
		{"datasets bad count", 200, `{"success":true,"result":{"count":"1","results":[]}}`, false},
		{"datasets bad results", 200, `{"success":true,"result":{"count":0,"results":{}}}`, false},
		{"datasets bad org", 200, badOrgRow, false},
	}
	for _, tc := range cases {
		status, body = tc.status, tc.body
		var err error
		if tc.flags {
			_, err = aneel.ListTariffFlags(ctx, 1, opt)
		} else {
			_, err = aneel.SearchDatasets(ctx, aneel.DatasetSearchQuery{Query: sampleQuery}, opt)
		}
		if err == nil {
			t.Errorf("%s: want error", tc.name)
		}
	}
}
