package transferegov_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/transferegov"
)

func strPtr(s string) *string { return &s }
func intPtr(n int64) *int64   { return &n }

func TestValidationAndErrors(t *testing.T) {
	t.Parallel()
	cases := []struct {
		name  string
		query transferegov.ActionPlanQuery
	}{
		{"year low", transferegov.ActionPlanQuery{Year: intPtr(2019)}},
		{"page low", transferegov.ActionPlanQuery{Page: intPtr(0)}},
		{"cnpj short", transferegov.ActionPlanQuery{BeneficiaryCnpj: strPtr("123")}},
		{"cnpj alpha dv", transferegov.ActionPlanQuery{BeneficiaryCnpj: strPtr("112223330001AB")}},
		{"cnpj over cap", transferegov.ActionPlanQuery{BeneficiaryCnpj: strPtr(strings.Repeat("x", 257))}},
		{"cnpj bad utf8", transferegov.ActionPlanQuery{BeneficiaryCnpj: strPtr("12\xff34")}},
		{"cnpj bad symbol", transferegov.ActionPlanQuery{BeneficiaryCnpj: strPtr("12!34567890123")}},
	}
	for _, tc := range cases {
		if _, err := transferegov.ListActionPlans(context.Background(), tc.query); err == nil {
			t.Errorf("%s: expected error", tc.name)
		}
	}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNotFound)
	}))
	defer srv.Close()
	_, err := transferegov.ListActionPlans(
		context.Background(),
		transferegov.ActionPlanQuery{},
		apis.WithBaseUrl(srv.URL),
	)
	if err == nil || !strings.Contains(err.Error(), "404") {
		t.Fatalf("expected 404 error, got %v", err)
	}
	_, err = transferegov.ListActionPlans(
		context.Background(),
		transferegov.ActionPlanQuery{},
		apis.WithBaseUrl("/relative"),
	)
	if err == nil {
		t.Fatal("expected error for relative baseUrl")
	}
	nullSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("null"))
	}))
	defer nullSrv.Close()
	_, err = transferegov.ListActionPlans(
		context.Background(),
		transferegov.ActionPlanQuery{},
		apis.WithBaseUrl(nullSrv.URL),
	)
	if err == nil {
		t.Fatal("expected error for null JSON body")
	}
}
