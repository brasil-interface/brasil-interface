package ctekey_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/ctekey"
)

const (
	valid       = "35260747300005000101570010000000011000000010"
	validSpaced = "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"
	validAlnum  = "35260712ABC34501DE35570010000000011100000005"
	badDigit    = "35260747300005000101570010000000011000000011"
	nfeModel    = "35260747300005000101550010000000011000000013"
	short       = "3526074730000500010157001000000001100000001"

	ruleLength = "cteKey.R1"
	ruleSymbol = "cteKey.R2"
	ruleLayout = "cteKey.R4"
	ruleModel  = "cteKey.R5"
	ruleCheck  = "cteKey.R6"

	ruleUF        = "cteKey.R12"
	ruleYearMonth = "cteKey.R13"
	ruleIssuer    = "cteKey.R14"
	ruleDigits    = "cteKey.R15"
	ruleEmission  = "cteKey.R16"
	ruleNumeric   = "cteKey.R17"

	period = "2026-07"
	padded = "00017286809725"

	fieldYearMonth = "yearMonth"
	fieldIssuer    = "issuer"
	fieldEmission  = "emissionType"
)

// wantError checks that err is a library error of kind, raised by fn with rule (C-ERR-3). It never compares messages.
func wantError(t *testing.T, err error, kind brasilinterface.Kind, fn, rule string) {
	t.Helper()
	var e *brasilinterface.Error
	if !errors.As(err, &e) {
		t.Fatalf("err = %v, want a library error", err)
	}
	if e.Kind != kind || e.Function != fn || e.Rule != rule {
		t.Fatalf("error = {%s %s %s}, want {%s %s %s}", e.Kind, e.Function, e.Rule, kind, fn, rule)
	}
}

// withLetter is valid with the byte at i replaced by the letter A.
func withLetter(i int) string {
	b := []byte(valid)
	b[i] = 'A'
	return string(b)
}

// fields is the record of valid, with the series and number not yet padded.
func fields() ctekey.Input {
	return ctekey.Input{
		Uf: "35", YearMonth: period, Issuer: "47300005000101", Model: "57",
		Series: "1", Number: "1", EmissionType: "1", NumericCode: "00000001",
	}
}

func TestIsValid(t *testing.T) {
	t.Parallel()
	for _, v := range []string{
		valid, validSpaced, validAlnum, "35260712abc34501de35570010000000011100000005", " " + valid + " ",
	} {
		if !ctekey.IsValid(v) {
			t.Errorf("IsValid(%q) = false, want true", v)
		}
	}
	for _, v := range []string{
		"", "   ", badDigit, nfeModel, short, withLetter(0), withLetter(18), "3526-" + valid[5:],
		"３" + valid[1:], strings.Repeat(" ", 245) + valid,
	} {
		if ctekey.IsValid(v) {
			t.Errorf("IsValid(%q) = true, want false", v)
		}
	}
}

func TestFormat(t *testing.T) {
	t.Parallel()
	for _, c := range []struct{ in, want string }{
		{valid, validSpaced},
		{validSpaced, validSpaced},
		{badDigit, "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0011"},
	} {
		got, err := ctekey.Format(c.in)
		if err != nil || got != c.want {
			t.Errorf("Format(%q) = %q, %v; want %q", c.in, got, err, c.want)
		}
	}
	for _, c := range []struct{ in, rule string }{
		{"", ruleLength},
		{short, ruleLength},
		{strings.Repeat(" ", 245) + valid, ruleLength},
		{"3526-" + valid[5:], ruleSymbol},
		{withLetter(0), ruleLayout},
		{nfeModel, ruleModel},
	} {
		_, err := ctekey.Format(c.in)
		wantError(t, err, brasilinterface.KindInvalidInput, "cteKey.format", c.rule)
	}
}

func TestParse(t *testing.T) {
	t.Parallel()
	for _, c := range []struct{ in, want string }{
		{validSpaced, valid},
		{"35260712abc34501de35570010000000011100000005", validAlnum},
		{badDigit, badDigit},
	} {
		got, err := ctekey.Parse(c.in)
		if err != nil || got != c.want {
			t.Errorf("Parse(%q) = %q, %v; want %q", c.in, got, err, c.want)
		}
	}
	for _, c := range []struct{ in, rule string }{
		{short, ruleLength},
		{"3526-" + valid[5:], ruleSymbol},
		{withLetter(0), ruleLayout},
		{nfeModel, ruleModel},
	} {
		_, err := ctekey.Parse(c.in)
		wantError(t, err, brasilinterface.KindInvalidInput, "cteKey.parse", c.rule)
	}
}

func TestGetInfo(t *testing.T) {
	t.Parallel()
	got, err := ctekey.GetInfo(valid)
	want := ctekey.Info{
		Uf: "35", YearMonth: period, Issuer: "47300005000101", Model: "57", Series: "001", Number: "000000001",
		EmissionType: "1", NumericCode: "00000001", CheckDigit: "0",
	}
	if err != nil || got != want {
		t.Errorf("GetInfo(valid) = %+v, %v; want %+v", got, err, want)
	}
	got, err = ctekey.GetInfo(validAlnum)
	want = ctekey.Info{
		Uf: "35", YearMonth: period, Issuer: "12ABC34501DE35", Model: "57", Series: "001", Number: "000000001",
		EmissionType: "1", NumericCode: "10000000", CheckDigit: "5",
	}
	if err != nil || got != want {
		t.Errorf("GetInfo(validAlnum) = %+v, %v; want %+v", got, err, want)
	}
	_, err = ctekey.GetInfo(badDigit)
	wantError(t, err, brasilinterface.KindInvalidCheckDigit, "cteKey.getInfo", ruleCheck)
	_, err = ctekey.GetInfo(nfeModel)
	wantError(t, err, brasilinterface.KindInvalidInput, "cteKey.getInfo", ruleModel)
	_, err = ctekey.GetInfo("")
	wantError(t, err, brasilinterface.KindInvalidInput, "cteKey.getInfo", ruleLength)
	_, err = ctekey.GetInfo(withLetter(0))
	wantError(t, err, brasilinterface.KindInvalidInput, "cteKey.getInfo", ruleLayout)
}

func TestBuild(t *testing.T) {
	t.Parallel()
	base := fields()
	got, err := ctekey.Build(&base)
	if err != nil || got != valid {
		t.Fatalf("Build(valid) = %q, %v; want %q", got, err, valid)
	}
	in := fields()
	in.Series, in.Number, in.NumericCode = "920", "000000001", "10000000"
	got, err = ctekey.Build(&in)
	if info, _ := ctekey.GetInfo(got); err != nil || info.Series != "920" {
		t.Errorf("Build(series 920) = %q, %v", got, err)
	}
}

func TestBuildTakesTheIssuer(t *testing.T) {
	t.Parallel()
	for _, c := range []struct{ issuer, want string }{
		{"47.300.005/0001-01", "47300005000101"},
		{"12.abc.345/01de-35", "12ABC34501DE35"},
		{"172.868.097-25", padded},
		{padded, padded},
	} {
		in := fields()
		in.Issuer = c.issuer
		got, err := ctekey.Build(&in)
		info, infoErr := ctekey.GetInfo(got)
		if err != nil || infoErr != nil || info.Issuer != c.want {
			t.Errorf("Build(issuer %q) = %q, %v; issuer %q, want %q", c.issuer, got, err, info.Issuer, c.want)
		}
	}
}

func TestBuildNamesTheFirstField(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		field, rule string
		edit        func(*ctekey.Input)
	}{
		{"uf", ruleUF, func(i *ctekey.Input) { i.Uf = "20" }},
		{"uf", ruleUF, func(i *ctekey.Input) { i.Uf = " 35" }},
		{fieldYearMonth, ruleYearMonth, func(i *ctekey.Input) { i.YearMonth = "2008-12" }},
		{fieldYearMonth, ruleYearMonth, func(i *ctekey.Input) { i.YearMonth = "2026-13" }},
		{fieldYearMonth, ruleYearMonth, func(i *ctekey.Input) { i.YearMonth = "2026-7" }},
		{fieldIssuer, ruleIssuer, func(i *ctekey.Input) { i.Issuer = "00000000000000" }},
		{fieldIssuer, ruleIssuer, func(i *ctekey.Input) { i.Issuer = "00117286809725" }},
		{fieldIssuer, ruleIssuer, func(i *ctekey.Input) { i.Issuer = "000ABCDEFGHIJK" }},
		{fieldIssuer, ruleIssuer, func(i *ctekey.Input) { i.Issuer = "1234" }},
		{"model", ruleModel, func(i *ctekey.Input) { i.Model = "55" }},
		{"model", ruleModel, func(i *ctekey.Input) { i.Model = "toString" }},
		{"series", ruleDigits, func(i *ctekey.Input) { i.Series = "1000" }},
		{"series", ruleDigits, func(i *ctekey.Input) { i.Series = "" }},
		{"number", ruleDigits, func(i *ctekey.Input) { i.Number = "000" }},
		{"number", ruleDigits, func(i *ctekey.Input) { i.Number = "1234567890" }},
		{fieldEmission, ruleEmission, func(i *ctekey.Input) { i.EmissionType = "2" }},
		{fieldEmission, ruleEmission, func(i *ctekey.Input) { i.EmissionType = "" }},
		{fieldEmission, ruleEmission, func(i *ctekey.Input) { i.EmissionType = "13" }},
		{"numericCode", ruleNumeric, func(i *ctekey.Input) { i.NumericCode = "1" }},
		{"uf", ruleUF, func(i *ctekey.Input) { i.Uf = "20"; i.Model = "55" }},
	} {
		in := fields()
		c.edit(&in)
		_, err := ctekey.Build(&in)
		wantError(t, err, brasilinterface.KindInvalidArgument, "cteKey.build", c.rule)
		var e *brasilinterface.Error
		errors.As(err, &e)
		if e.Field != c.field {
			t.Errorf("field = %q, want %q (rule %s)", e.Field, c.field, c.rule)
		}
	}
}

// TestBuildRefusesNil checks that a nil input is refused by R11, not a crash.
func TestBuildRefusesNil(t *testing.T) {
	t.Parallel()
	_, err := ctekey.Build(nil)
	var e *brasilinterface.Error
	if !errors.As(err, &e) || e.Rule != "cteKey.R11" || e.Field != "fields" {
		t.Fatalf("Build(nil) = %v, want cteKey.R11 on fields", err)
	}
}
