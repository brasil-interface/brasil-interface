package bcbrates_test

import (
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/bcbrates"
)

const (
	testMonth       = "2026-10"
	testDay         = "2026-12-01"
	testPeriodStart = "2026-12-08"
	testValueKey    = "value"
	testNope        = "nope"
	keyModality     = "Modalidade"
	keyPosition     = "Posicao"
	keyInstitution  = "InstituicaoFinanceira"
	keyCnpj8        = "cnpj8"
	keyRatePerMonth = "TaxaJurosAoMes"
	keyRatePerYear  = "TaxaJurosAoAno"
	badBaseURL      = "ftp://bad"
)

func strPtr(s string) *string { return &s }
func i64Ptr(n int64) *int64   { return &n }

func sampleHomeRow(pos int) map[string]any {
	return map[string]any{
		"Mes": "Out-2026", keyModality: "Financiamento imobiliário com taxas de mercado - Prefixado",
		keyPosition: pos, keyInstitution: "BANCO EXEMPLO S.A.",
		keyRatePerMonth: 0.95, keyRatePerYear: 12.0, keyCnpj8: "00000001", "anoMes": testMonth,
	}
}

func sampleDailyRow(pos int) map[string]any {
	return map[string]any{
		"InicioPeriodo": testDay, "FimPeriodo": "2026-12-07",
		"codigoSegmento": nil, "Segmento": "PESSOA FÍSICA",
		"codigoModalidade": nil, keyModality: "Cheque especial - Prefixado",
		keyPosition: pos, keyInstitution: "BANCO EXEMPLO S.A.",
		keyRatePerMonth: 2.5, keyRatePerYear: 34.49, keyCnpj8: "00000001",
	}
}

func serveJSON(t *testing.T, status int, body any, lastPath *string) apis.Option {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if lastPath != nil {
			*lastPath = r.URL.RequestURI()
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		_ = json.NewEncoder(w).Encode(body)
	}))
	t.Cleanup(srv.Close)
	return apis.WithBaseUrl(srv.URL)
}

func TestHomeLoanRatesValidation(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	long := strings.Repeat("x", 257)
	queries := []bcbrates.HomeLoanRatesQuery{
		{YearMonth: long},
		{YearMonth: "\xff"},
		{YearMonth: "   "},
		{YearMonth: "2026-13"},
		{YearMonth: "2026-1"},
		{YearMonth: "2026010"},
		{YearMonth: "abcd-10"},
		{YearMonth: testMonth, Modality: strPtr("   ")},
		{YearMonth: testMonth, Page: i64Ptr(0)},
		{YearMonth: testMonth, Page: i64Ptr(10_000_001)},
	}
	for _, q := range queries {
		if _, err := bcbrates.ListHomeLoanRates(ctx, q); err == nil {
			t.Fatalf("expected error for %+v", q)
		}
	}
	q := bcbrates.HomeLoanRatesQuery{YearMonth: testMonth}
	if _, err := bcbrates.ListHomeLoanRates(ctx, q, apis.WithBaseUrl(badBaseURL)); err == nil {
		t.Fatal("expected error for bad base URL")
	}
}

func TestHomeLoanRatesHTTP(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	rows := make([]map[string]any, 101)
	for i := range rows {
		rows[i] = sampleHomeRow(i + 1)
	}
	var path string
	opt := serveJSON(t, 200, map[string]any{testValueKey: rows}, &path)
	q := bcbrates.HomeLoanRatesQuery{YearMonth: testMonth, Modality: strPtr("Banco's Test"), Page: i64Ptr(2)}
	page, err := bcbrates.ListHomeLoanRates(ctx, q, opt)
	if err != nil || !page.HasMore || len(page.Items) != 100 {
		t.Fatalf("unexpected page len=%d hasMore=%v err=%v", len(page.Items), page.HasMore, err)
	}
	if !strings.Contains(path, "Banco%27%27s%20Test") || !strings.Contains(path, "$top=101&$skip=100") {
		t.Fatalf("unexpected path: %s", path)
	}
	assertHomeLoanErrors(ctx, t)
}

func assertHomeLoanStatusAndBodies(ctx context.Context, t *testing.T, q bcbrates.HomeLoanRatesQuery) {
	t.Helper()
	badBodies := []any{
		[]any{},
		map[string]any{"other": []any{}},
		map[string]any{testValueKey: []any{testNope}},
	}
	for i, bad := range badBodies {
		if _, err := bcbrates.ListHomeLoanRates(ctx, q, serveJSON(t, 200, bad, nil)); err == nil {
			t.Fatalf("expected shape error for bad body %d", i)
		}
	}
	if _, err := bcbrates.ListHomeLoanRates(ctx, q, serveJSON(t, 404, map[string]any{}, nil)); err == nil {
		t.Fatal("expected not found for 404")
	}
	if _, err := bcbrates.ListHomeLoanRates(ctx, q, serveJSON(t, 500, map[string]any{}, nil)); err == nil {
		t.Fatal("expected upstream for 500")
	}
}

func assertHomeLoanErrors(ctx context.Context, t *testing.T) {
	t.Helper()
	q := bcbrates.HomeLoanRatesQuery{YearMonth: testMonth}
	assertHomeLoanStatusAndBodies(ctx, t, q)
	fields := []string{
		"anoMes", "Mes", keyModality, keyPosition, keyInstitution, keyCnpj8, keyRatePerMonth, keyRatePerYear,
	}
	for _, field := range fields {
		r := maps.Clone(sampleHomeRow(1))
		delete(r, field)
		body := map[string]any{testValueKey: []any{r}}
		if _, err := bcbrates.ListHomeLoanRates(ctx, q, serveJSON(t, 200, body, nil)); err == nil {
			t.Fatalf("expected error when missing %s", field)
		}
	}
	r := maps.Clone(sampleHomeRow(1))
	r[keyPosition] = "bad"
	body := map[string]any{testValueKey: []any{r}}
	if _, err := bcbrates.ListHomeLoanRates(ctx, q, serveJSON(t, 200, body, nil)); err == nil {
		t.Fatal("expected error when Posicao is string")
	}
}

func TestDailyRatesValidation(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	queries := []bcbrates.DailyRatesQuery{
		{StartDate: "   "},
		{StartDate: "2026-02-30"},
		{StartDate: testDay, Segment: strPtr("   ")},
		{StartDate: testDay, Modality: strPtr("   ")},
		{StartDate: testDay, Page: i64Ptr(0)},
	}
	for _, q := range queries {
		if _, err := bcbrates.ListDailyRates(ctx, q); err == nil {
			t.Fatalf("expected error for %+v", q)
		}
	}
	q := bcbrates.DailyRatesQuery{StartDate: testDay}
	if _, err := bcbrates.ListDailyRates(ctx, q, apis.WithBaseUrl(badBaseURL)); err == nil {
		t.Fatal("expected error for bad base URL")
	}
}

func TestDailyRatesHTTP(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	rows := make([]map[string]any, 101)
	for i := range rows {
		rows[i] = sampleDailyRow(i + 1)
	}
	var path string
	opt := serveJSON(t, 200, map[string]any{testValueKey: rows}, &path)
	q := bcbrates.DailyRatesQuery{
		StartDate: testDay,
		Segment:   strPtr("PESSOA FÍSICA"),
		Modality:  strPtr("Cheque especial - Prefixado"),
	}
	page, err := bcbrates.ListDailyRates(ctx, q, opt)
	if err != nil || !page.HasMore || len(page.Items) != 100 {
		t.Fatalf("unexpected page=%+v err=%v", len(page.Items), err)
	}
	if !strings.Contains(path, "InicioPeriodo%20eq%20%272026-12-01%27") {
		t.Fatalf("unexpected path: %s", path)
	}
	assertDailyErrors(ctx, t)
}

func assertDailyErrors(ctx context.Context, t *testing.T) {
	t.Helper()
	q := bcbrates.DailyRatesQuery{StartDate: testDay}
	for i, bad := range []any{[]any{}, map[string]any{testValueKey: []any{testNope}}} {
		if _, err := bcbrates.ListDailyRates(ctx, q, serveJSON(t, 200, bad, nil)); err == nil {
			t.Fatalf("expected error for bad daily body %d", i)
		}
	}
	fields := []string{
		"InicioPeriodo", "FimPeriodo", "Segmento", keyModality,
		keyPosition, keyInstitution, keyCnpj8, keyRatePerMonth, keyRatePerYear,
	}
	for _, field := range fields {
		r := maps.Clone(sampleDailyRow(1))
		delete(r, field)
		body := map[string]any{testValueKey: []any{r}}
		if _, err := bcbrates.ListDailyRates(ctx, q, serveJSON(t, 200, body, nil)); err == nil {
			t.Fatalf("expected error when daily missing %s", field)
		}
	}
}

func TestDailyPeriods(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	if _, err := bcbrates.ListDailyPeriods(ctx, apis.WithBaseUrl(badBaseURL)); err == nil {
		t.Fatal("expected error for bad base URL")
	}
	row := map[string]any{"inicioPeriodo": testPeriodStart, "fimPeriodo": "2026-12-14"}
	var path string
	opt := serveJSON(t, 200, map[string]any{testValueKey: []any{row}}, &path)
	periods, err := bcbrates.ListDailyPeriods(ctx, opt)
	if err != nil || len(periods) != 1 || periods[0].StartDate != testPeriodStart {
		t.Fatalf("unexpected periods=%+v err=%v", periods, err)
	}
	badBodies := []any{
		[]any{},
		map[string]any{testValueKey: []any{testNope}},
		map[string]any{testValueKey: []any{map[string]any{"fimPeriodo": "2026-12-14"}}},
		map[string]any{testValueKey: []any{map[string]any{"inicioPeriodo": testPeriodStart}}},
	}
	for i, bad := range badBodies {
		if _, err := bcbrates.ListDailyPeriods(ctx, serveJSON(t, 200, bad, nil)); err == nil {
			t.Fatalf("expected upstream for bad periods %d: %s", i, fmt.Sprint(bad))
		}
	}
}
