package nferejection_test

import (
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nferejection"
)

func TestIsValid(t *testing.T) {
	t.Parallel()
	for _, v := range []string{"100", "204", "301", "1000", "1368", " 204 ", "2 04"} {
		if !nferejection.IsValid(v) {
			t.Errorf("IsValid(%q) = false, want true", v)
		}
	}
	for _, v := range []string{"000", "20", "2040", "20400", "20A", "", "   ", "２０４", strings.Repeat("2", 257)} {
		if nferejection.IsValid(v) {
			t.Errorf("IsValid(%q) = true, want false", v)
		}
	}
}

func deref(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

func TestGetFound(t *testing.T) {
	t.Parallel()
	const catRejected = "rejected"
	fix204 := "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente."
	fix301 := "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas."
	cases := []struct {
		input string
		want  nferejection.Info
		fix   string
	}{
		{"100", nferejection.Info{Code: "100", Category: "processing", Message: "Autorizado o uso da NF-e"}, ""},
		{" 204 ", nferejection.Info{
			Code: "204", Category: catRejected, Message: "Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
		}, fix204},
		{"301", nferejection.Info{
			Code: "301", Category: "denied", Message: "Uso Denegado: Irregularidade fiscal do emitente",
		}, fix301},
		{"1000", nferejection.Info{
			Code: "1000", Category: catRejected, Message: "Município do fato gerador do IBS informado indevidamente",
		}, ""},
		{"1368", nferejection.Info{
			Code: "1368", Category: catRejected,
			Message: "Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]",
		}, ""},
	}
	for _, tc := range cases {
		got, ok := nferejection.Get(tc.input)
		if !ok || got.Code != tc.want.Code || got.Category != tc.want.Category || got.Message != tc.want.Message {
			t.Fatalf("Get(%q) = %+v, %v, want %+v", tc.input, got, ok, tc.want)
		}
		if gotFix := deref(got.Fix); gotFix != tc.fix {
			t.Fatalf("Get(%q).Fix = %q, want %q", tc.input, gotFix, tc.fix)
		}
	}
}

func TestGetNotFound(t *testing.T) {
	t.Parallel()
	for _, v := range []string{"000", "20A", "", strings.Repeat("2", 257)} {
		if _, ok := nferejection.Get(v); ok {
			t.Errorf("Get(%q) found, want none", v)
		}
	}
}
