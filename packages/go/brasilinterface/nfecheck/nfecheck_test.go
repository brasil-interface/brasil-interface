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

	validNCM     = "01012100"
	validCFOP    = "5102"
	validCST     = "000"
	defaultPrice = "10.00"
	errNegative  = "negative_amount"
	errInvalid   = "invalid_amount"
	errItemTotal = "item_total_mismatch"
)

func TestExpectedTotal(t *testing.T) {
	t.Parallel()
	assertExpectedTotal(t, 10000, 500, 200, 1700, 11000)
	assertExpectedTotal(t, 0, 0, 0, 0, 0)
	for _, args := range [][4]int64{{-1, 0, 0, 0}, {0, -1, 0, 0}, {0, 0, -1, 0}, {0, 0, 0, -1}} {
		_, err := nfecheck.ExpectedTotal(args[0], args[1], args[2], args[3])
		var e *brasilinterface.Error
		if !errors.As(err, &e) {
			t.Fatalf("ExpectedTotal(%v) err = %v, want a library error", args, err)
		}
		if e.Kind != brasilinterface.KindInvalidInput ||
			e.Function != "nfeCheck.expectedTotal" || e.Rule != "nfeCheck.R1" {
			t.Fatalf(
				"error = {%s %s %s}, want {invalid_input nfeCheck.expectedTotal nfeCheck.R1}",
				e.Kind, e.Function, e.Rule,
			)
		}
	}
}

func assertExpectedTotal(t *testing.T, prod, disc, deson, add, want int64) {
	t.Helper()
	got, err := nfecheck.ExpectedTotal(prod, disc, deson, add)
	if err != nil || got != want {
		t.Fatalf("ExpectedTotal = %d, %v; want %d, nil", got, err, want)
	}
}

func checkCase(key, cnpj, recipient string, prod, total int64) nfecheck.Input {
	return nfecheck.Input{
		AccessKey: key, IssuerCnpj: cnpj, RecipientDocument: recipient,
		ProductsTotalCents: prod, InvoiceTotalCents: total,
	}
}

func TestCheck(t *testing.T) {
	t.Parallel()
	withAdj := checkCase(validKey, issuer, "", 10000, 10000)
	withAdj.DiscountCents = 500
	withAdj.AdditionsCents = 500
	for _, c := range []struct {
		name string
		in   nfecheck.Input
		want []string
	}{
		{"valid empty recipient", withAdj, []string{}},
		{"valid whitespace recipient", checkCase(validKey, issuer, "   ", 10000, 10000), []string{}},
		{"valid cpf recipient", checkCase(validKey, issuer, "172.868.097-25", 10000, 10000), []string{}},
		{"valid cnpj recipient", checkCase(validKey, issuer, otherIssuer, 10000, 10000), []string{}},
		{
			"multiple issues in order",
			checkCase(badKey, "47300005000102", "123", 10000, 9999),
			[]string{"invalid_access_key", "invalid_issuer_cnpj", "invalid_recipient_document", "total_mismatch"},
		},
		{"issuer mismatch", checkCase(validKey, otherIssuer, "", 10000, 10000), []string{"issuer_key_mismatch"}},
		{"negative product", checkCase(validKey, "47300005000101", "", -100, -100), []string{errNegative}},
		{"negative total", checkCase(validKey, issuer, "", 10000, -1), []string{errNegative}},
	} {
		in := c.in
		if got := nfecheck.Check(&in); !slices.Equal(got, c.want) {
			t.Errorf("%s: Check = %v, want %v", c.name, got, c.want)
		}
	}
}

func itemCase(tax, qty, price string, total int64) nfecheck.ItemInput {
	return nfecheck.ItemInput{
		NcmCode: validNCM, CfopCode: validCFOP, TaxSituation: tax,
		Quantity: qty, UnitPrice: price, ItemTotalCents: total,
	}
}

func TestCheckItem(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		name string
		in   nfecheck.ItemInput
		want []string
	}{
		{"valid cst", itemCase(validCST, "2.5", defaultPrice, 2500), []string{}},
		{"valid csosn", itemCase("102", "3", "0.3333", 100), []string{}},
		{"tolerance +1 trimmed", itemCase(validCST, " 2 ", defaultPrice, 2001), []string{}},
		{"tolerance -1", itemCase(validCST, "2", defaultPrice, 1999), []string{}},
		{"half even 0.005 -> 0", itemCase(validCST, "1", "0.005", 0), []string{}},
		{"half even 0.015 -> 2", itemCase(validCST, "1", "0.015", 2), []string{}},
		{"half even 0.025 -> 2", itemCase(validCST, "1", "0.025", 2), []string{}},
		{"half even rejects half up", itemCase(validCST, "1", "0.005", 2), []string{errItemTotal}},
		{"above half rounds up", itemCase(validCST, "1", "0.0250000001", 1), []string{errItemTotal}},
		{"tolerance +2 mismatch", itemCase(validCST, "2", defaultPrice, 2002), []string{errItemTotal}},
		{
			"multiple issues in order",
			nfecheck.ItemInput{"00000000", "9999", "99", "2", defaultPrice, 2500},
			[]string{"invalid_ncm", "invalid_cfop", "invalid_tax_situation", errItemTotal},
		},
		{"negative qty", itemCase(validCST, "-1", defaultPrice, 1000), []string{errInvalid}},
		{"negative price", itemCase(validCST, "1", "-10.00", 1000), []string{errInvalid}},
		{"negative total", itemCase(validCST, "1", defaultPrice, -1), []string{errInvalid}},
		{"trailing dot", itemCase(validCST, "1.", defaultPrice, 1000), []string{errInvalid}},
		{"leading dot", itemCase(validCST, ".5", defaultPrice, 500), []string{errInvalid}},
		{"comma decimal", itemCase(validCST, "1,5", defaultPrice, 1500), []string{errInvalid}},
		{"qty frac too long", itemCase(validCST, "1.23456", "1.00", 123), []string{errInvalid}},
		{"price frac too long", itemCase(validCST, "1", "1.01234567890", 101), []string{errInvalid}},
		{"int too long", itemCase(validCST, "100000000000", "1.00", 100), []string{errInvalid}},
		{"bom kept by c-norm-2 trim", itemCase(validCST, "\ufeff1", defaultPrice, 1000), []string{errInvalid}},
		{
			"max decimal product",
			itemCase(validCST, "99999999999.9999", "99999999999.9999999999", 0),
			[]string{errItemTotal},
		},
	} {
		in := c.in
		if got := nfecheck.CheckItem(&in); !slices.Equal(got, c.want) {
			t.Errorf("%s: CheckItem = %v, want %v", c.name, got, c.want)
		}
	}
}

func TestNilRecordIsReadAsEmpty(t *testing.T) {
	t.Parallel()
	if got, want := nfecheck.Check(nil), nfecheck.Check(&nfecheck.Input{}); !slices.Equal(got, want) {
		t.Errorf("Check(nil) = %v, want %v", got, want)
	}
	if got, want := nfecheck.CheckItem(nil), nfecheck.CheckItem(&nfecheck.ItemInput{}); !slices.Equal(got, want) {
		t.Errorf("CheckItem(nil) = %v, want %v", got, want)
	}
}
