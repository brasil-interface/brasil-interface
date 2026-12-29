package nferejection_test

import (
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nferejection"
)

func TestIsValid(t *testing.T) {
	t.Parallel()
	for _, v := range []string{"100", "204", "301", " 204 ", "2 04"} {
		if !nferejection.IsValid(v) {
			t.Errorf("IsValid(%q) = false, want true", v)
		}
	}
	for _, v := range []string{"000", "20", "2040", "20A", "", "   ", "２０４", strings.Repeat("2", 257)} {
		if nferejection.IsValid(v) {
			t.Errorf("IsValid(%q) = true, want false", v)
		}
	}
}

func TestGetFound(t *testing.T) {
	t.Parallel()
	want := nferejection.Info{
		Code:     "100",
		Category: "processing",
		Message:  "Autorizado o uso da NF-e",
	}
	got, ok := nferejection.Get("100")
	if !ok || got != want {
		t.Fatalf("Get(100) = %+v, %v, want %+v, true", got, ok, want)
	}
	got, ok = nferejection.Get(" 204 ")
	if !ok || got.Category != "rejected" || got.Message != "Rejeição: Duplicidade de NF-e [nRec:999999999999999]" {
		t.Fatalf("Get( 204 ) = %+v, %v, want rejected duplicidade", got, ok)
	}
	got, ok = nferejection.Get("301")
	if !ok || got.Category != "denied" || got.Message != "Uso Denegado: Irregularidade fiscal do emitente" {
		t.Fatalf("Get(301) = %+v, %v, want denied emitente", got, ok)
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
