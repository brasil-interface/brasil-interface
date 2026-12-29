package nfecheck_test

import (
	"errors"
	"slices"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nfecheck"
)

const (
	validKey    = "35260747300005000101550010000000011000000013"
	badKey      = "35260747300005000101550010000000011000000014"
	issuer      = "47.300.005/0001-01"
	otherIssuer = "11.222.333/0001-81"
)

func TestExpectedTotal(t *testing.T) {
	t.Parallel()
	got, err := nfecheck.ExpectedTotal(10000, 500, 200, 1700)
	if err != nil || got != 11000 {
		t.Fatalf("ExpectedTotal = %d, %v; want 11000, nil", got, err)
	}
	got, err = nfecheck.ExpectedTotal(0, 0, 0, 0)
	if err != nil || got != 0 {
		t.Fatalf("ExpectedTotal(0...) = %d, %v; want 0, nil", got, err)
	}
	for _, args := range [][4]int64{{-1, 0, 0, 0}, {0, -1, 0, 0}, {0, 0, -1, 0}, {0, 0, 0, -1}} {
		_, err := nfecheck.ExpectedTotal(args[0], args[1], args[2], args[3])
		var e *brasilinterface.Error
		if !errors.As(err, &e) {
			t.Fatalf("ExpectedTotal(%v) err = %v, want a library error", args, err)
		}
		if e.Kind != brasilinterface.KindInvalidInput || e.Function != "nfeCheck.expectedTotal" || e.Rule != "nfeCheck.R1" {
			t.Fatalf("error = {%s %s %s}, want {invalid_input nfeCheck.expectedTotal nfeCheck.R1}", e.Kind, e.Function, e.Rule)
		}
	}
}

func TestCheck(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		name      string
		key       string
		issuer    string
		recipient string
		prod      int64
		disc      int64
		deson     int64
		add       int64
		total     int64
		want      []string
	}{
		{"valid empty recipient", validKey, issuer, "", 10000, 500, 0, 500, 10000, []string{}},
		{"valid whitespace recipient", validKey, issuer, "   ", 10000, 0, 0, 0, 10000, []string{}},
		{"valid cpf recipient", validKey, issuer, "172.868.097-25", 10000, 0, 0, 0, 10000, []string{}},
		{"valid cnpj recipient", validKey, issuer, otherIssuer, 10000, 0, 0, 0, 10000, []string{}},
		{
			"multiple issues in order", badKey, "47300005000102", "123", 10000, 0, 0, 0, 9999,
			[]string{"invalid_access_key", "invalid_issuer_cnpj", "invalid_recipient_document", "total_mismatch"},
		},
		{"issuer mismatch", validKey, otherIssuer, "", 10000, 0, 0, 0, 10000, []string{"issuer_key_mismatch"}},
		{"negative product", validKey, "47300005000101", "", -100, 0, 0, 0, -100, []string{"negative_amount"}},
		{"negative total", validKey, issuer, "", 10000, 0, 0, 0, -1, []string{"negative_amount"}},
	} {
		got := nfecheck.Check(c.key, c.issuer, c.recipient, c.prod, c.disc, c.deson, c.add, c.total)
		if !slices.Equal(got, c.want) {
			t.Errorf("%s: Check = %v, want %v", c.name, got, c.want)
		}
	}
}
