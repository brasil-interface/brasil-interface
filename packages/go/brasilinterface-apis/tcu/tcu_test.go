package tcu_test

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/tcu"
)

const (
	rulingsRoute  = "/api/acordao/recupera-acordaos?inicio=0&quantidade=2"
	debarredRoute = "/api/publico/responsaveis-inidoneos"
	rulingRow     = `{"key":"ACORDAO-COMPLETO-0000001","tipo":"ACÓRDÃO","anoAcordao":"2025",` +
		`"titulo":"Acórdão 1/2025","numeroAcordao":"1","numeroAta":null,"colegiado":"Plenário",` +
		`"dataSessao":"01/02/2025","relator":"Relator Exemplo","situacao":"OFICIALIZADO",` +
		`"sumario":"Resumo exemplo","urlArquivo":null,"urlArquivoPdf":"https://example.test/a.pdf",` +
		`"urlAcordao":"https://example.test/a"}`
	debarredRow = `{"numeroProcessoFormatado":"000.001/2025-0","nome":"EMPRESA EXEMPLO LTDA",` +
		`"tipoRegistro":"CNPJ","numeroRegistro":"00.000.000/0001-91","municipio":"BRASILIA",` +
		`"uf":"DF","numeroAcordaoFormatado":"1/2025","dataAcordao":"01/02/2025",` +
		`"dataTransitoEmJulgado":"02/03/2025","dataFinalSancao":"03/04/2030",` +
		`"linkDeliberacoesProcesso":"https://example.test/d","linkAcompanhamentoProcesso":"https://example.test/t"}`
)

type reply struct {
	status int
	body   string
}

func checkRequest(t *testing.T, r *http.Request, method, route, checkBody string) {
	t.Helper()
	if r.Method != method || r.URL.RequestURI() != route {
		t.Errorf("unexpected %s %s; want %s %s", r.Method, r.URL.RequestURI(), method, route)
	}
	if checkBody == "" {
		return
	}
	if ct := r.Header.Get("Content-Type"); ct != "application/json" {
		t.Errorf("Content-Type = %q; want application/json", ct)
	}
	raw, _ := io.ReadAll(r.Body)
	if string(raw) != checkBody {
		t.Errorf("body = %q; want %q", string(raw), checkBody)
	}
}

func serve(t *testing.T, method, route string, rep reply, checkBody string) apis.Option {
	t.Helper()
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		checkRequest(t, r, method, route, checkBody)
		w.WriteHeader(rep.status)
		_, _ = io.WriteString(w, rep.body)
	}))
	t.Cleanup(s.Close)
	return apis.WithBaseUrl(s.URL)
}

func kindOf(err error) apis.Kind {
	var e *apis.Error
	if errors.As(err, &e) {
		return e.Kind
	}
	return ""
}

func TestListRulingsReadsRowsAndHandles404(t *testing.T) {
	t.Parallel()
	opt := serve(t, http.MethodGet, rulingsRoute, reply{http.StatusOK, "[" + rulingRow + "]"}, "")
	rows, err := tcu.ListRulings(context.Background(), 0, 2, opt)
	if err != nil || len(rows) != 1 || rows[0].SessionDate != "2025-02-01" || rows[0].MinutesNumber != nil {
		t.Fatalf("rows = %+v, %v", rows, err)
	}
	if rows[0].Summary == nil || *rows[0].Summary != "Resumo exemplo" {
		t.Fatalf("summary = %v", rows[0].Summary)
	}
	opt404 := serve(t, http.MethodGet, rulingsRoute, reply{http.StatusNotFound, ""}, "")
	if _, err := tcu.ListRulings(context.Background(), 0, 2, opt404); kindOf(err) != apis.KindNotFound {
		t.Errorf("404: %v; want not_found", err)
	}
}

func TestListRulingsRejectsBadShapes(t *testing.T) {
	t.Parallel()
	badBodies := []string{
		`{}`,
		`null`,
		`[` + strings.Replace(rulingRow, `"01/02/2025"`, `"2025-02-01"`, 1) + `]`,
		`[` + strings.Replace(rulingRow, `"01/02/2025"`, `"31/02/2025"`, 1) + `]`,
		`[` + strings.Replace(rulingRow, `"Resumo exemplo"`, `42`, 1) + `]`,
	}
	for _, bad := range badBodies {
		opt := serve(t, http.MethodGet, rulingsRoute, reply{http.StatusOK, bad}, "")
		if _, err := tcu.ListRulings(context.Background(), 0, 2, opt); kindOf(err) != apis.KindUpstream {
			t.Errorf("body %s: %v; want upstream", bad, err)
		}
	}
}

func TestListRulingsRefusesInvalidArgsAndOptions(t *testing.T) {
	t.Parallel()
	_, err := tcu.ListRulings(context.Background(), 0, 1, apis.WithTimeout(0))
	if kindOf(err) != apis.KindInvalidArgument {
		t.Errorf("bad timeout: %v", err)
	}
	if _, err := tcu.ListRulings(context.Background(), -1, 1); kindOf(err) != apis.KindInvalidArgument {
		t.Errorf("negative offset: %v", err)
	}
	if _, err := tcu.ListRulings(context.Background(), 0, 101); kindOf(err) != apis.KindInvalidArgument {
		t.Errorf("limit 101: %v", err)
	}
}

func TestListDebarredCompaniesFiltersAndHandlesStatuses(t *testing.T) {
	t.Parallel()
	body := `[{"tipoRegistro":"CPF"},` + debarredRow + `]`
	opt := serve(t, http.MethodPost, debarredRoute, reply{http.StatusOK, body}, "{}")
	rows, err := tcu.ListDebarredCompanies(context.Background(), opt)
	if err != nil || len(rows) != 1 || rows[0].RulingDate != "2025-02-01" || rows[0].SanctionEndDate != "2030-04-03" {
		t.Fatalf("rows = %+v, %v", rows, err)
	}
	_, err = tcu.ListDebarredCompanies(context.Background(), apis.WithTimeout(0))
	if kindOf(err) != apis.KindInvalidArgument {
		t.Errorf("bad timeout: %v", err)
	}
	opt404 := serve(t, http.MethodPost, debarredRoute, reply{http.StatusNotFound, ""}, "{}")
	if _, err := tcu.ListDebarredCompanies(context.Background(), opt404); kindOf(err) != apis.KindNotFound {
		t.Errorf("404: %v; want not_found", err)
	}
	opt500 := serve(t, http.MethodPost, debarredRoute, reply{http.StatusInternalServerError, ""}, "{}")
	if _, err := tcu.ListDebarredCompanies(context.Background(), opt500); kindOf(err) != apis.KindUpstream {
		t.Errorf("500: %v; want upstream", err)
	}
}

func TestListDebarredCompaniesRejectsBadShapes(t *testing.T) {
	t.Parallel()
	badBodies := []string{
		`{}`,
		`null`,
		`[{"municipio":"BRASILIA"}]`,
		`[` + strings.Replace(debarredRow, `"01/02/2025"`, `"2025-02-01"`, 1) + `]`,
	}
	for _, bad := range badBodies {
		opt := serve(t, http.MethodPost, debarredRoute, reply{http.StatusOK, bad}, "{}")
		if _, err := tcu.ListDebarredCompanies(context.Background(), opt); kindOf(err) != apis.KindUpstream {
			t.Errorf("body %s: %v; want upstream", bad, err)
		}
	}
}
