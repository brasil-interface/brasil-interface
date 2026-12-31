package ibgesidra_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/ibgesidra"
)

const (
	hdrJSON    = `{"NC":"Nível Territorial (Código)","V":"Valor"}`
	rowDims    = `"D1C":"1","D1N":"B","D2C":"2","D2N":"V","D3C":"2023","D3N":"2023"`
	allTok     = "all"
	tableField = "table"
)

func validQuery() *ibgesidra.SidraQuery {
	return &ibgesidra.SidraQuery{
		Table:          "1612",
		TerritoryLevel: "1",
		Territory:      allTok,
		Variable:       "214",
		Period:         "2023",
	}
}

func withTable(table string) *ibgesidra.SidraQuery {
	q := validQuery()
	q.Table = table
	return q
}

func withFilters(filters ...ibgesidra.SidraClassificationFilter) *ibgesidra.SidraQuery {
	q := validQuery()
	q.Classifications = filters
	return q
}

func serveBody(t *testing.T, status int, body string) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(srv.Close)
	return srv
}

func TestValidationAndOptions(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	if _, err := ibgesidra.Query(ctx, validQuery(), apis.WithBaseUrl("bad-url")); err == nil {
		t.Fatal("expected bad baseUrl error")
	}
	tooMany := make([]ibgesidra.SidraClassificationFilter, 11)
	for i := range tooMany {
		tooMany[i] = ibgesidra.SidraClassificationFilter{ID: strconv.Itoa(i + 1), Categories: allTok}
	}
	cases := []struct {
		name  string
		query *ibgesidra.SidraQuery
		want  string
	}{
		{"nil-query", nil, "query"},
		{"invalid-utf8", withTable("\xff"), tableField},
		{"over-cap", withTable(string(make([]byte, 257))), tableField},
		{"empty", withTable("   "), tableField},
		{"bad-grammar", withTable("abc"), tableField},
		{"too-many", withFilters(tooMany...), "classifications"},
		{"bad-id", withFilters(ibgesidra.SidraClassificationFilter{ID: "x", Categories: allTok}), "id"},
		{"bad-cats", withFilters(ibgesidra.SidraClassificationFilter{ID: "81", Categories: "x"}), "categories"},
	}
	for _, tc := range cases {
		_, err := ibgesidra.Query(ctx, tc.query)
		var apiErr *apis.Error
		if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindInvalidArgument || apiErr.Field != tc.want {
			t.Errorf("%s: got %v, want invalid_argument on %s", tc.name, err, tc.want)
		}
	}
}

func TestBadUpstreamBodies(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	hdrD4 := `{"NC":"Nível Territorial (Código)","V":"Valor","D4N":"Sexo"}`
	bodies := []string{
		"{",
		"{}",
		"[]",
		"[1]",
		`[{"NC":"bad","V":"Valor"}]`,
		`[{"NC":"Nível Territorial (Código)","V":"Valor","D4N":123}]`,
		"[" + hdrJSON + ",null]",
		"[" + hdrJSON + ",1]",
		"[" + hdrJSON + `,{"NC":"1","NN":"B","V":"a",` + rowDims + "}]",
		"[" + hdrJSON + `,{"NC":"1","NN":"B","V":"AB",` + rowDims + "}]",
		"[" + hdrJSON + `,{"NC":1,"NN":"B","V":"1",` + rowDims + "}]",
		"[" + hdrJSON + `,{"NC":"1","NN":"B","MC":1,"V":"1",` + rowDims + "}]",
		"[" + hdrJSON + `,{"NC":"1","NN":"B",` + rowDims + "}]",
		"[" + hdrD4 + `,{"NC":"1","NN":"B","V":"1",` + rowDims + `,"D4C":"4","D4N":9}]`,
	}
	for _, body := range bodies {
		srv := serveBody(t, http.StatusOK, body)
		_, err := ibgesidra.Query(ctx, validQuery(), apis.WithBaseUrl(srv.URL))
		var apiErr *apis.Error
		if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindUpstream {
			t.Errorf("body %s: got %v, want upstream", body, err)
		}
	}
}

func TestMultiClassificationsAndStatuses(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	hdrMulti := `{"NC":"Nível Territorial (Código)","V":"Valor","D10N":"Dez","D4N":"Sexo","D2N":"Var"}`
	rowMulti := `{"NC":"1","NN":"B","MC":null,"MN":"","V":"10.00",` + rowDims +
		`,"D4C":"4","D4N":"Homens","D10C":"1","D10N":"Um"}`
	srv := serveBody(t, http.StatusOK, "["+hdrMulti+","+rowMulti+"]")
	q := withFilters(ibgesidra.SidraClassificationFilter{ID: "2", Categories: "4"})
	rows, err := ibgesidra.Query(ctx, q, apis.WithBaseUrl(srv.URL))
	if err != nil {
		t.Fatal(err)
	}
	if len(rows) != 1 || len(rows[0].Classifications) != 2 ||
		rows[0].Classifications[0].Classification != "Sexo" ||
		rows[0].Classifications[1].Classification != "Dez" {
		t.Fatalf("unexpected rows: %+v", rows)
	}
	srv404 := serveBody(t, http.StatusNotFound, "missing")
	_, err = ibgesidra.Query(ctx, validQuery(), apis.WithBaseUrl(srv404.URL))
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindNotFound {
		t.Fatalf("404: got %v, want not_found", err)
	}
}
