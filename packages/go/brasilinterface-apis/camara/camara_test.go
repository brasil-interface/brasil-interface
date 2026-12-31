package camara_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/camara"
)

const (
	deputyStatus = `{"nome":"Dep","siglaPartido":"PT","siglaUf":"RR","idLegislatura":57,` +
		`"situacao":"Exercicio","email":"dep@camara.leg.br","urlFoto":null,"gabinete":null}`
	deputyOK = `{"dados":{"id":220538,"nomeCivil":"Nome","ultimoStatus":` + deputyStatus +
		`,"escolaridade":null,"ufNascimento":null,"municipioNascimento":null,"urlWebsite":null}}`
	billBase = `{"id":2196833,"siglaTipo":"PEC","codTipo":136,"numero":45,"ano":2019,` +
		`"ementa":"Ementa","dataApresentacao":null,"descricaoTipo":null,"ementaDetalhada":null,` +
		`"keywords":null,"statusProposicao":"bad","urlInteiroTeor":null}`
)

func serveJSON(t *testing.T, body string) string {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(srv.Close)
	return srv.URL
}

func serveStatus(t *testing.T, status int, body string) string {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	t.Cleanup(srv.Close)
	return srv.URL
}

func assertKind(t *testing.T, err error, want apis.Kind) {
	t.Helper()
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != want {
		t.Fatalf("got %v; want kind %v", err, want)
	}
}

func TestValidationAndBadOption(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	_, err := camara.ListBills(ctx, "PL\xff", 2023, 1)
	assertKind(t, err, apis.KindInvalidInput)

	_, err = camara.GetDeputy(ctx, 1, apis.WithTimeout(0))
	assertKind(t, err, apis.KindInvalidArgument)
}

func TestNullCabinetAndMalformedReplies(t *testing.T) {
	t.Parallel()
	ctx := context.Background()

	dep, err := camara.GetDeputy(ctx, 220538, apis.WithBaseUrl(serveJSON(t, deputyOK)))
	if err != nil || dep == nil || dep.Email == nil || *dep.Email != "dep@camara.leg.br" {
		t.Fatalf("GetDeputy = (%+v, %v); want email dep@camara.leg.br", dep, err)
	}

	for _, body := range []string{
		`{}`,
		`{"dados":[{"id":0}]}`,
	} {
		_, err = camara.ListDeputies(ctx, "RR", apis.WithBaseUrl(serveJSON(t, body)))
		assertKind(t, err, apis.KindUpstream)
	}

	depNullStatus := `{"dados":{"id":220538,"nomeCivil":"Nome","ultimoStatus":null,` +
		`"escolaridade":null,"ufNascimento":null,"municipioNascimento":null,"urlWebsite":null}}`
	badSt := `{"nome":"Dep","siglaPartido":"PT","siglaUf":"RR","idLegislatura":57,` +
		`"situacao":"Exercicio","email":null,"urlFoto":null,"gabinete":"bad"}`
	depBadCab := `{"dados":{"id":220538,"nomeCivil":"Nome","ultimoStatus":` + badSt +
		`,"escolaridade":null,"ufNascimento":null,"municipioNascimento":null,"urlWebsite":null}}`
	for _, body := range []string{
		`not-json`,
		`{"dados":null}`,
		depNullStatus,
		depBadCab,
	} {
		_, err = camara.GetDeputy(ctx, 220538, apis.WithBaseUrl(serveJSON(t, body)))
		assertKind(t, err, apis.KindUpstream)
	}

	_, err = camara.GetBill(ctx, 2196833, apis.WithBaseUrl(serveJSON(t, `{"dados":`+billBase+`}`)))
	assertKind(t, err, apis.KindUpstream)

	_, err = camara.ListBills(ctx, "PL", 2024, 0)
	assertKind(t, err, apis.KindInvalidArgument)
	for _, body := range []string{
		`not-json`,
		`{}`,
		`{"dados":[{"id":0}],"links":[]}`,
		`{"dados":[]}`,
		`{"dados":[],"links":[1]}`,
	} {
		_, err = camara.ListBills(ctx, "PL", 2024, 1, apis.WithBaseUrl(serveJSON(t, body)))
		assertKind(t, err, apis.KindUpstream)
	}
	_, err = camara.ListBills(ctx, "PL", 2024, 1, apis.WithBaseUrl(serveStatus(t, http.StatusNotFound, `{}`)))
	assertKind(t, err, apis.KindNotFound)
	errURL := serveStatus(t, http.StatusInternalServerError, `{}`)
	_, err = camara.ListBills(ctx, "PL", 2024, 1, apis.WithBaseUrl(errURL))
	assertKind(t, err, apis.KindUpstream)
}
