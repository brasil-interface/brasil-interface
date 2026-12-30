package ipeadata_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/ipeadata"
)

const (
	fullMetaJSON = `{"SERCODIGO":"S","SERNOME":"Name","SERCOMENTARIO":null,` +
		`"SERATUALIZACAO":"2026-01-01T00:00:00Z","BASNOME":"Macro","FNTSIGLA":"IBGE",` +
		`"FNTNOME":"IBGE","FNTURL":"www.ibge.gov.br","PERNOME":"Mensal","UNINOME":"-",` +
		`"MULNOME":null,"SERSTATUS":"A","TEMCODIGO":9,"PAICODIGO":"BRA","SERNUMERICA":false}`
	sampleValuesJSON = `{"value":[` +
		`{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},` +
		`{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},` +
		`{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},` +
		`{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""},` +
		`{"SERCODIGO":"S","VALDATA":"1980-04-01","VALVALOR":0,"NIVNOME":"","TERCODIGO":""}` +
		`]}`
)

func startStub(t *testing.T, seen *[]string) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		*seen = append(*seen, r.URL.RequestURI())
		w.Header().Set("Content-Type", "application/json")
		if r.URL.Path == "/api/odata4/Metadados('A''B*C')" {
			_, _ = w.Write([]byte(`{"value":[]}`))
			return
		}
		_, _ = w.Write([]byte(sampleValuesJSON))
	}))
	t.Cleanup(srv.Close)
	return srv
}

func TestEncodingAndExpansion(t *testing.T) {
	t.Parallel()
	var seen []string
	srv := startStub(t, &seen)
	ctx := context.Background()

	meta, err := ipeadata.GetMetadata(ctx, "A'B*C", apis.WithBaseUrl(srv.URL))
	if err != nil || meta != nil {
		t.Fatalf("got (%v, %v), want (nil, nil)", meta, err)
	}
	if seen[0] != "/api/odata4/Metadados('A%27%27B%2AC')" {
		t.Fatalf("unexpected path: %q", seen[0])
	}

	rows, err := ipeadata.GetValues(ctx, "S", apis.WithBaseUrl(srv.URL))
	if err != nil {
		t.Fatalf("unexpected err: %v", err)
	}
	got := valueStrings(rows)
	want := []string{"0.0000000076183", "12300", "0", "<nil>", "0"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
}

func TestMetadataAndUpstreamShapes(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := ipeadata.GetMetadata(ctx, "\xff")
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindInvalidInput || apiErr.Rule != "ipeadata.R1" {
		t.Fatalf("invalid UTF-8: got %v, want invalid_input/ipeadata.R1", err)
	}

	srv := serveBody(t, `{"value":[`+strings.Replace(fullMetaJSON, "false", "null", 1)+`]}`)
	meta, err := ipeadata.GetMetadata(ctx, "S", apis.WithBaseUrl(srv.URL))
	if err != nil || meta == nil || meta.Numeric != nil {
		t.Fatalf("null numeric: got (%v, %v)", meta, err)
	}

	for _, body := range []string{
		`{"value":[` + strings.Replace(fullMetaJSON, `"TEMCODIGO":9`, `"TEMCODIGO":1.5`, 1) + `]}`,
		`{"value":[` + strings.Replace(fullMetaJSON, `"TEMCODIGO":9`, `"TEMCODIGO":2147483648`, 1) + `]}`,
	} {
		_, callErr := ipeadata.GetMetadata(ctx, "S", apis.WithBaseUrl(serveBody(t, body).URL))
		assertUpstream(t, callErr, body)
	}
	for _, body := range []string{
		`{}`,
		`{"value":[{"SERCODIGO":"S","VALDATA":"bad","VALVALOR":1,"NIVNOME":"","TERCODIGO":""}]}`,
		`{"value":[{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":"1","NIVNOME":"","TERCODIGO":""}]}`,
	} {
		_, callErr := ipeadata.GetValues(ctx, "S", apis.WithBaseUrl(serveBody(t, body).URL))
		assertUpstream(t, callErr, body)
	}
}

func serveBody(t *testing.T, body string) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(srv.Close)
	return srv
}

func assertUpstream(t *testing.T, err error, body string) {
	t.Helper()
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindUpstream {
		t.Fatalf("%s: got %v, want upstream", body, err)
	}
}

func valueStrings(rows []ipeadata.SeriesValue) []string {
	got := make([]string, len(rows))
	for i, row := range rows {
		if row.Value == nil {
			got[i] = "<nil>"
		} else {
			got[i] = *row.Value
		}
	}
	return got
}
