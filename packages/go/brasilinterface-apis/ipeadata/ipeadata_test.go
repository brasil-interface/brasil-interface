package ipeadata_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"reflect"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/ipeadata"
)

const sampleValuesJSON = `{"value":[` +
	`{"SERCODIGO":"S","VALDATA":"1979-12-01T00:00:00-02:00","VALVALOR":7.6183E-09,"NIVNOME":"","TERCODIGO":""},` +
	`{"SERCODIGO":"S","VALDATA":"1980-01-01","VALVALOR":1.23e4,"NIVNOME":"","TERCODIGO":""},` +
	`{"SERCODIGO":"S","VALDATA":"1980-02-01","VALVALOR":-0.0,"NIVNOME":"","TERCODIGO":""},` +
	`{"SERCODIGO":"S","VALDATA":"1980-03-01","VALVALOR":null,"NIVNOME":"","TERCODIGO":""}` +
	`]}`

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
	want := []string{"0.0000000076183", "12300", "0", "<nil>"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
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
