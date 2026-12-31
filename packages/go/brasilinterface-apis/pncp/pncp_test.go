package pncp_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/pncp"
)

const (
	startDay     = "2026-12-01"
	endDay       = "2026-12-02"
	sampleTender = `{
		"numeroControlePNCP": "11222333000181-1-000001/2026",
		"numeroCompra": "PE-001",
		"anoCompra": 2026,
		"processo": "PROC-001/2026",
		"situacaoCompraNome": "Divulgada no PNCP",
		"orgaoEntidade": {"cnpj": "11222333000181", "razaoSocial": "PREFEITURA EXEMPLO"},
		"unidadeOrgao": {"municipioNome": "Vila Exemplo", "nomeUnidade": "SECRETARIA EXEMPLO", "ufSigla": "SP"},
		"modalidadeId": 6,
		"modalidadeNome": "Pregão - Eletrônico",
		"objetoCompra": "Material.",
		"valorTotalEstimado": 125.50,
		"dataPublicacaoPncp": "2026-12-01T09:00:00"
	}`
	sampleOrgan = `{"cnpj":"11222333000181","razaoSocial":"EXEMPLO","statusAtivo":true,"validado":false}`
)

func serve(t *testing.T, status int, body string) apis.Option {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(status)
		if body != "" {
			_, _ = w.Write([]byte(body))
		}
	}))
	t.Cleanup(srv.Close)
	return apis.WithBaseUrl(srv.URL)
}

func assertKind(t *testing.T, err error, want apis.Kind) {
	t.Helper()
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != want {
		t.Fatalf("got err=%v, want kind=%v", err, want)
	}
}

func TestListTendersValidationAndReplies(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	_, err := pncp.ListTenders(ctx, pncp.TenderQuery{StartDate: "2026-02-30", EndDate: "2026-03-01", Modality: 6})
	assertKind(t, err, apis.KindInvalidInput)
	_, err = pncp.ListTenders(ctx, pncp.TenderQuery{StartDate: "bad", EndDate: "2026-03-01", Modality: 6})
	assertKind(t, err, apis.KindInvalidInput)
	_, err = pncp.ListTenders(ctx, pncp.TenderQuery{StartDate: startDay, EndDate: "bad", Modality: 6})
	assertKind(t, err, apis.KindInvalidInput)
	_, err = pncp.ListTenders(ctx, pncp.TenderQuery{StartDate: startDay, EndDate: endDay, Modality: 0})
	assertKind(t, err, apis.KindInvalidArgument)
	zero := int64(0)
	badPage := pncp.TenderQuery{StartDate: startDay, EndDate: endDay, Modality: 6, Page: &zero}
	_, err = pncp.ListTenders(ctx, badPage)
	assertKind(t, err, apis.KindInvalidArgument)
	_, err = pncp.ListTenders(ctx, pncp.TenderQuery{StartDate: "2026-12-05", EndDate: startDay, Modality: 6})
	assertKind(t, err, apis.KindInvalidArgument)

	q := pncp.TenderQuery{StartDate: startDay, EndDate: endDay, Modality: 6}
	page, err := pncp.ListTenders(ctx, q, serve(t, http.StatusNoContent, ""))
	if err != nil || len(page.Items) != 0 || page.HasMore {
		t.Fatalf("204: got %+v, err=%v", page, err)
	}
	okBody := `{"data":[` + sampleTender + `],"numeroPagina":1,"totalPaginas":2}`
	page, err = pncp.ListTenders(ctx, q, serve(t, http.StatusOK, okBody))
	if err != nil || !page.HasMore || len(page.Items) != 1 || *page.Items[0].EstimatedTotal != "125.5" {
		t.Fatalf("200 fallback: got %+v, err=%v", page, err)
	}
	_, err = pncp.ListTenders(ctx, q, serve(t, http.StatusNotFound, `{}`))
	assertKind(t, err, apis.KindNotFound)

	badYear := strings.Replace(sampleTender, `"anoCompra": 2026`, `"anoCompra": "bad"`, 1)
	bigYear := strings.Replace(sampleTender, `"anoCompra": 2026`, `"anoCompra": 9007199254740993`, 1)
	badMod := strings.Replace(sampleTender, `"modalidadeId": 6`, `"modalidadeId": 1.5`, 1)
	badEst := strings.Replace(sampleTender, `125.50`, `1e5`, 1)
	missingField := strings.Replace(sampleTender, `"objetoCompra": "Material.",`, ``, 1)
	for _, body := range []string{
		`not-json`,
		`{"numeroPagina":1,"totalPaginas":1}`,
		`{"data":[` + sampleTender + `]}`,
		`{"data":[{"numeroControlePNCP":"x"}],"paginasRestantes":0}`,
		`{"data":[` + missingField + `],"paginasRestantes":0}`,
		`{"data":[` + badYear + `],"paginasRestantes":0}`,
		`{"data":[` + bigYear + `],"paginasRestantes":0}`,
		`{"data":[` + badMod + `],"paginasRestantes":0}`,
		`{"data":[` + badEst + `],"paginasRestantes":0}`,
		`{"data":[` + sampleTender + `],"paginasRestantes":"bad"}`,
		`{"data":[` + sampleTender + `],"numeroPagina":"bad","totalPaginas":2}`,
		`{"data":[` + sampleTender + `],"numeroPagina":1,"totalPaginas":"bad"}`,
	} {
		_, err = pncp.ListTenders(ctx, q, serve(t, http.StatusOK, body))
		assertKind(t, err, apis.KindUpstream)
	}
}

func TestGetOrganValidationAndReplies(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := pncp.GetOrgan(ctx, strings.Repeat("1", 257))
	assertKind(t, err, apis.KindInvalidArgument)
	_, err = pncp.GetOrgan(ctx, string([]byte{0xff}))
	assertKind(t, err, apis.KindInvalidInput)
	_, err = pncp.GetOrgan(ctx, "123")
	assertKind(t, err, apis.KindInvalidArgument)
	_, err = pncp.GetOrgan(ctx, "11222333000181", apis.WithBaseUrl("bad"))
	assertKind(t, err, apis.KindInvalidArgument)

	organ, err := pncp.GetOrgan(ctx, "11444777000161", serve(t, http.StatusNotFound, `{}`))
	if err != nil || organ != nil {
		t.Fatalf("404: got %+v, err=%v", organ, err)
	}
	_, err = pncp.GetOrgan(ctx, "00000000000000", serve(t, http.StatusBadRequest, `{}`))
	assertKind(t, err, apis.KindInvalidInput)
	_, err = pncp.GetOrgan(ctx, "11222333000181", serve(t, http.StatusOK, `not-json`))
	assertKind(t, err, apis.KindUpstream)
	_, err = pncp.GetOrgan(ctx, "11222333000181", serve(t, http.StatusOK, `{"cnpj":"11222333000181"}`))
	assertKind(t, err, apis.KindUpstream)

	organ, err = pncp.GetOrgan(ctx, " 11.222.333/0001-81 ", serve(t, http.StatusOK, sampleOrgan))
	if err != nil || organ == nil || !organ.Active || organ.Validated {
		t.Fatalf("200: got %+v, err=%v", organ, err)
	}
}
