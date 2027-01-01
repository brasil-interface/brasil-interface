package siconfi_test

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/siconfi"
)

const (
	ruleR2   = "siconfi.R2"
	ruleErr2 = "C-ERR-2"
)

func strPtr(s string) *string                                { return &s }
func stmtPtr(s siconfi.StatementType) *siconfi.StatementType { return &s }
func perPtr(p siconfi.Periodicity) *siconfi.Periodicity      { return &p }

func serveBody(t *testing.T, status int, body string) *httptest.Server {
	t.Helper()
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		_, _ = io.WriteString(w, body)
	}))
	t.Cleanup(s.Close)
	return s
}

func wantKind(t *testing.T, err error, kind apis.Kind, rule string) {
	t.Helper()
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) {
		t.Fatalf("got err=%v; want *apis.Error(%s, %s)", err, kind, rule)
	}
	if apiErr.Kind != kind || apiErr.Rule != rule {
		t.Fatalf("got (%s, %s, %s); want (%s, %s)", apiErr.Kind, apiErr.Rule, apiErr.Message, kind, rule)
	}
}

func TestListEntitiesErrors(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := siconfi.ListEntities(ctx, apis.WithBaseUrl("ftp://bad"))
	wantKind(t, err, apis.KindInvalidArgument, "C-NET-2")

	for _, tc := range []struct {
		status int
		body   string
		kind   apis.Kind
		rule   string
	}{
		{http.StatusOK, `{"items":[],"hasMore":true}`, apis.KindUpstream, ruleR2},
		{http.StatusOK, `{"items":[]}`, apis.KindUpstream, ruleR2},
		{http.StatusOK, `not-json`, apis.KindUpstream, ruleR2},
		{http.StatusNotFound, `{}`, apis.KindNotFound, "siconfi.R9"},
		{http.StatusInternalServerError, `{}`, apis.KindUpstream, ruleErr2},
		{http.StatusOK, `{"items":[1],"hasMore":false}`, apis.KindUpstream, ruleErr2},
		{http.StatusOK, `{"items":[{"cod_ibge":"x"}],"hasMore":false}`, apis.KindUpstream, ruleErr2},
		{http.StatusOK, `{"items":[{}],"hasMore":true}`, apis.KindUpstream, ruleR2},
	} {
		srv := serveBody(t, tc.status, tc.body)
		_, err = siconfi.ListEntities(ctx, apis.WithBaseUrl(srv.URL))
		wantKind(t, err, tc.kind, tc.rule)
	}

	badCap := serveBody(t, http.StatusOK, `{"items":[{"cod_ibge":1,"ente":"U","capital":"9",`+
		`"regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":100,`+
		`"cnpj":"00000000000100"}],"hasMore":false}`)
	_, err = siconfi.ListEntities(ctx, apis.WithBaseUrl(badCap.URL))
	wantKind(t, err, apis.KindUpstream, "siconfi.R3")
}

func TestListEntitiesPaginated(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	pages := 0
	paged := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		pages++
		if r.URL.Query().Get("offset") == "" {
			_, _ = io.WriteString(w, `{"items":[{"cod_ibge":1,"ente":"Uniao","capital":"0  ",`+
				`"regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":100,`+
				`"cnpj":"00000000000100"}],"hasMore":true}`)
			return
		}
		_, _ = io.WriteString(w, `{"items":[{"cod_ibge":3550308,"ente":"SP","capital":"1  ",`+
			`"regiao":"SE","uf":"SP","esfera":"M","exercicio":2024,"populacao":200,`+
			`"cnpj":"46395000000139"}],"hasMore":false}`)
	}))
	t.Cleanup(paged.Close)
	got, err := siconfi.ListEntities(ctx, apis.WithBaseUrl(paged.URL))
	if err != nil || len(got) != 2 || got[0].IsCapital || !got[1].IsCapital || pages != 2 {
		t.Fatalf("got=%+v err=%v pages=%d", got, err, pages)
	}
}

func TestGetRreoOptionsAndErrors(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := siconfi.GetRreo(
		ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 35}, apis.WithBaseUrl("ftp://bad"),
	)
	wantKind(t, err, apis.KindInvalidArgument, "C-NET-2")
	_, err = siconfi.GetRreo(
		ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 35, StatementType: stmtPtr("bogus")},
	)
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R4")
	_, err = siconfi.GetRreo(
		ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 35, Annex: strPtr(strings.Repeat("a", 257))},
	)
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R7")
	_, err = siconfi.GetRreo(ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 35, Annex: strPtr("\xff")})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R7")
	_, err = siconfi.GetRreo(ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 35, Annex: strPtr("   ")})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R7")
	_, err = siconfi.GetRreo(ctx, siconfi.RreoQuery{Year: 0, Period: 1, EntityCode: 35})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R4")
	_, err = siconfi.GetRreo(ctx, siconfi.RreoQuery{Year: 2024, Period: 7, EntityCode: 35})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R4")
	_, err = siconfi.GetRreo(ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 0})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R4")

	bad := serveBody(t, http.StatusOK, `{"items":[{"exercicio":"bad"}],"hasMore":false}`)
	_, err = siconfi.GetRreo(ctx, siconfi.RreoQuery{Year: 2024, Period: 1, EntityCode: 35}, apis.WithBaseUrl(bad.URL))
	wantKind(t, err, apis.KindUpstream, "C-ERR-2")

	ok := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Query().Get("no_anexo") != "RREO-Anexo 01" {
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		_, _ = io.WriteString(w, `{"items":[{"exercicio":2024,"demon`+`strativo":"RREO Simplificado",`+
			`"periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP",`+
			`"populacao":1,"anexo":"RREO-Anexo 01","esfera":"E","rotulo":"L","coluna":"C",`+
			`"cod_conta":"A","conta":"D","valor":10.5}],"hasMore":false}`)
	}))
	t.Cleanup(ok.Close)
	got, err := siconfi.GetRreo(ctx, siconfi.RreoQuery{
		Year: 2024, Period: 1, EntityCode: 35,
		StatementType: stmtPtr(siconfi.StatementSimplified),
		Annex:         strPtr("RREO-Anexo 01"),
	}, apis.WithBaseUrl(ok.URL))
	if err != nil || len(got) != 1 || got[0].Value != "10.5" {
		t.Fatalf("got=%+v err=%v", got, err)
	}
}

func TestGetRgfOptionsAndErrors(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := siconfi.GetRgf(
		ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "E"}, apis.WithBaseUrl("ftp://bad"),
	)
	wantKind(t, err, apis.KindInvalidArgument, "C-NET-2")
	_, err = siconfi.GetRgf(
		ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "E", Periodicity: perPtr("bogus")},
	)
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(
		ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "E", StatementType: stmtPtr("bogus")},
	)
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(
		ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "E", Annex: strPtr(" ")},
	)
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R7")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{Year: 0, Period: 1, EntityCode: 35, Power: "E"})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{
		Year: 2024, Period: 3, EntityCode: 35, Power: "E", Periodicity: perPtr(siconfi.PeriodicitySemestral),
	})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 0, Power: "E"})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{
		Year: 2024, Period: 1, EntityCode: 35, Power: strings.Repeat("E", 257),
	})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "\xff"})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "EE"})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")
	_, err = siconfi.GetRgf(ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "X"})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R5")

	bad := serveBody(t, http.StatusOK, `{"items":[{"exercicio":"bad"}],"hasMore":false}`)
	_, err = siconfi.GetRgf(
		ctx, siconfi.RgfQuery{Year: 2024, Period: 1, EntityCode: 35, Power: "E"}, apis.WithBaseUrl(bad.URL),
	)
	wantKind(t, err, apis.KindUpstream, "C-ERR-2")

	ok := serveBody(t, http.StatusOK, `{"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S",`+
		`"instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E","populacao":1,`+
		`"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L","coluna":"C","cod_conta":"A",`+
		`"conta":"D","valor":-1.25}],"hasMore":false}`)
	got, err := siconfi.GetRgf(ctx, siconfi.RgfQuery{
		Year: 2024, Period: 1, EntityCode: 4305371, Power: "e",
		Periodicity:   perPtr(siconfi.PeriodicitySemestral),
		StatementType: stmtPtr(siconfi.StatementSimplified),
		Annex:         strPtr("RGF-Anexo 01"),
	}, apis.WithBaseUrl(ok.URL))
	if err != nil || len(got) != 1 || got[0].Value != "-1.25" {
		t.Fatalf("got=%+v err=%v", got, err)
	}
}

func TestGetDcaOptionsAndErrors(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := siconfi.GetDca(ctx, siconfi.DcaQuery{Year: 2023, EntityCode: 35}, apis.WithBaseUrl("ftp://bad"))
	wantKind(t, err, apis.KindInvalidArgument, "C-NET-2")
	_, err = siconfi.GetDca(ctx, siconfi.DcaQuery{Year: 2023, EntityCode: 35, Annex: strPtr("")})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R7")
	_, err = siconfi.GetDca(ctx, siconfi.DcaQuery{Year: 0, EntityCode: 35})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R6")
	_, err = siconfi.GetDca(ctx, siconfi.DcaQuery{Year: 2023, EntityCode: 0})
	wantKind(t, err, apis.KindInvalidArgument, "siconfi.R6")

	bad := serveBody(t, http.StatusOK, `{"items":[{"exercicio":"bad"}],"hasMore":false}`)
	_, err = siconfi.GetDca(ctx, siconfi.DcaQuery{Year: 2023, EntityCode: 35}, apis.WithBaseUrl(bad.URL))
	wantKind(t, err, apis.KindUpstream, "C-ERR-2")

	ok := serveBody(t, http.StatusOK, `{"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,`+
		`"uf":"SP","anexo":"DCA-Anexo I-AB","rotulo":"L","coluna":"C","cod_conta":"A",`+
		`"conta":"D","valor":0,"populacao":1}],"hasMore":false}`)
	got, err := siconfi.GetDca(
		ctx, siconfi.DcaQuery{Year: 2023, EntityCode: 35, Annex: strPtr("DCA-Anexo I-AB")}, apis.WithBaseUrl(ok.URL),
	)
	if err != nil || len(got) != 1 || got[0].Value != "0" {
		t.Fatalf("got=%+v err=%v", got, err)
	}
}
