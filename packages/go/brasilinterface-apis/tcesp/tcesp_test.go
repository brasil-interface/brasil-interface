package tcesp_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/tcesp"
)

const testSlug = "alfa"

func TestListMunicipalities(t *testing.T) {
	t.Parallel()
	const body = `[{"municipio":"vila-verde","municipio_extenso":"Vila Verde"},` +
		`{"municipio":"aguas-de-teste","municipio_extenso":"Águas de Teste"}]`
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/json/municipios" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte(body))
	}))
	defer srv.Close()

	rows, err := tcesp.ListMunicipalities(context.Background(), apis.WithBaseUrl(srv.URL))
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if len(rows) != 2 || rows[0].Slug != "aguas-de-teste" || rows[1].Slug != "vila-verde" {
		t.Fatalf("unexpected rows: %+v", rows)
	}
}

func TestListRevenuesPreservesVerbatimBrazilianAmounts(t *testing.T) {
	t.Parallel()
	const body = `[{"orgao":"PREFEITURA","mes":"Janeiro","ds_fonte_recurso":"01",` +
		`"ds_cd_aplicacao_fixo":"110","ds_alinea":"Taxa &quot;X&quot;","ds_subalinea":"","vl_arrecadacao":"3.792,38"}]`
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/json/receitas/municipio-alfa/2024/1" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte(body))
	}))
	defer srv.Close()

	rows, err := tcesp.ListRevenues(
		context.Background(),
		tcesp.RevenueQuery{Municipality: "  MUNICIPIO-ALFA ", Year: 2024, Month: 1},
		apis.WithBaseUrl(srv.URL),
	)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if len(rows) != 1 || rows[0].Amount != "3.792,38" || rows[0].Heading != `Taxa &quot;X&quot;` {
		t.Fatalf("unexpected rows: %+v", rows)
	}
}

func TestValidationAndUpstreamErrors(t *testing.T) {
	t.Parallel()
	cases := []struct {
		name  string
		query tcesp.RevenueQuery
		field string
	}{
		{"over cap", tcesp.RevenueQuery{Municipality: strings.Repeat("a", 257), Year: 2024, Month: 1}, "municipality"},
		{"path traversal", tcesp.RevenueQuery{Municipality: "../admin", Year: 2024, Month: 1}, "municipality"},
		{"year low", tcesp.RevenueQuery{Municipality: testSlug, Year: 2013, Month: 1}, "year"},
		{"year high", tcesp.RevenueQuery{Municipality: testSlug, Year: 2101, Month: 1}, "year"},
		{"month low", tcesp.RevenueQuery{Municipality: testSlug, Year: 2024, Month: 0}, "month"},
		{"month high", tcesp.RevenueQuery{Municipality: testSlug, Year: 2024, Month: 13}, "month"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			_, err := tcesp.ListRevenues(context.Background(), tc.query)
			var apiErr *apis.Error
			if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindInvalidArgument || apiErr.Field != tc.field {
				t.Fatalf("got err=%v, want invalid_argument field=%s", err, tc.field)
			}
		})
	}
}

func TestOptionsCheckedBeforeQuery(t *testing.T) {
	t.Parallel()
	bad := tcesp.RevenueQuery{Municipality: "bad!", Year: 1, Month: 99}
	_, err := tcesp.ListRevenues(context.Background(), bad, apis.WithTimeout(0))
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Field != "timeout" {
		t.Fatalf("got err=%v, want timeout", err)
	}
	_, err = tcesp.ListMunicipalities(context.Background(), apis.WithTimeout(0))
	if !errors.As(err, &apiErr) || apiErr.Field != "timeout" {
		t.Fatalf("got err=%v, want timeout", err)
	}
}

func assertAPIKind(t *testing.T, err error, want apis.Kind) {
	t.Helper()
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != want {
		t.Fatalf("got err=%v, want %v", err, want)
	}
}

func TestErrorsAndBadShapes(t *testing.T) {
	t.Parallel()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/m/api/json/municipios":
			_, _ = w.Write([]byte(`[{"municipio":"alfa"}]`))
		case "/r/api/json/receitas/alfa/2024/1":
			_, _ = w.Write([]byte(`[{"orgao":"PREFEITURA"}]`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	q := tcesp.RevenueQuery{Municipality: testSlug, Year: 2024, Month: 1}
	_, err := tcesp.ListMunicipalities(context.Background(), apis.WithBaseUrl(srv.URL+"/nf"))
	assertAPIKind(t, err, apis.KindNotFound)
	_, err = tcesp.ListMunicipalities(context.Background(), apis.WithBaseUrl(srv.URL+"/m"))
	assertAPIKind(t, err, apis.KindUpstream)
	_, err = tcesp.ListRevenues(context.Background(), q, apis.WithBaseUrl(srv.URL+"/nf"))
	assertAPIKind(t, err, apis.KindNotFound)
	_, err = tcesp.ListRevenues(context.Background(), q, apis.WithBaseUrl(srv.URL+"/r"))
	assertAPIKind(t, err, apis.KindUpstream)
}
