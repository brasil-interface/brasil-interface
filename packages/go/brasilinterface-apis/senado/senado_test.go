package senado_test

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/senado"
)

func serveBody(t *testing.T, body string) apis.Option {
	t.Helper()
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = io.WriteString(w, body)
	}))
	t.Cleanup(s.Close)
	return apis.WithBaseUrl(s.URL)
}

func assertUpstream(t *testing.T, err error) {
	t.Helper()
	var apiErr *apis.Error
	if !errors.As(err, &apiErr) || apiErr.Kind != apis.KindUpstream {
		t.Fatalf("got %v, want upstream error", err)
	}
}

func TestListSenatorsRejectsMalformedEnvelopes(t *testing.T) {
	t.Parallel()
	bodies := []string{
		"not json",
		"{}",
		`{"ListaParlamentarEmExercicio":{}}`,
		`{"ListaParlamentarEmExercicio":{"Parlamentares":{}}}`,
		`{"ListaParlamentarEmExercicio":{"Parlamentares":{"Parlamentar":[123]}}}`,
		`{"ListaParlamentarEmExercicio":{"Parlamentares":{"Parlamentar":[{}]}}}`,
	}
	for _, body := range bodies {
		_, err := senado.ListSenators(context.Background(), serveBody(t, body))
		assertUpstream(t, err)
	}
}

func TestGetSenatorRejectsMalformedEnvelope(t *testing.T) {
	t.Parallel()
	_, err := senado.GetSenator(context.Background(), 1, serveBody(t, "{}"))
	assertUpstream(t, err)
}

func TestGetMatterRejectsMalformedShapes(t *testing.T) {
	t.Parallel()
	bodies := []string{
		`{"DetalheMateria":{"Materia":123}}`,
		`{"DetalheMateria":{"Materia":{}}}`,
		`{"DetalheMateria":{"Materia":{"IdentificacaoMateria":{},"DadosBasicosMateria":123}}}`,
	}
	for _, body := range bodies {
		_, err := senado.GetMatter(context.Background(), 1, serveBody(t, body))
		assertUpstream(t, err)
	}
}
