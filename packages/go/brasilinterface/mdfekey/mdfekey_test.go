package mdfekey_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/mdfekey"
)

const (
	valid       = "35260747300005000101580010000000011000000014"
	validSpaced = "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014"
	validAlnum  = "35260712ABC34501DE35580010000000011100000009"
	validSeries = "35260700017286809725589200000000011100000002"
	badDigit    = "35260747300005000101580010000000011000000015"
	cteModel    = "35260747300005000101570010000000011000000010"
	short       = "3526074730000500010158001000000001100000001"

	ruleLength = "mdfeKey.R1"
	ruleSymbol = "mdfeKey.R2"
	ruleLayout = "mdfeKey.R4"
	ruleModel  = "mdfeKey.R5"
	ruleCheck  = "mdfeKey.R6"

	ruleUF        = "mdfeKey.R12"
	ruleYearMonth = "mdfeKey.R13"
	ruleIssuer    = "mdfeKey.R14"
	ruleDigits    = "mdfeKey.R15"
	ruleEmission  = "mdfeKey.R16"
	ruleNumeric   = "mdfeKey.R17"
	ruleSeries    = "mdfeKey.R18"

	fieldIssuer = "issuer"
	fieldSeries = "series"
	period      = "2026-07"
	padded      = "00017286809725"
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

// fields is the record of valid.
func fields() mdfekey.Input {
	return mdfekey.Input{
		Uf: "35", YearMonth: period, Issuer: "47300005000101",
		Series: "1", Number: "1", EmissionType: "1", NumericCode: "00000001",
	}
}

func TestIsValid(t *testing.T) {
	t.Parallel()
	for _, v := range []string{valid, validSpaced, validAlnum, validSeries, " " + valid + " "} {
		if !mdfekey.IsValid(v) {
			t.Errorf("IsValid(%q) = false, want true", v)
		}
	}
	for _, v := range []string{
		"", badDigit, cteModel, short, withLetter(0), withLetter(18), "3526-" + valid[5:],
		"３" + valid[1:], strings.Repeat(" ", 245) + valid,
	} {
		if mdfekey.IsValid(v) {
			t.Errorf("IsValid(%q) = true, want false", v)
		}
	}
}

func TestFormatAndParse(t *testing.T) {
	t.Parallel()
	got, err := mdfekey.Format(badDigit)
	if want := "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0015"; err != nil || got != want {
		t.Errorf("Format(badDigit) = %q, %v; want %q", got, err, want)
	}
	got, err = mdfekey.Parse(validSpaced)
	if err != nil || got != valid {
		t.Errorf("Parse(validSpaced) = %q, %v; want %q", got, err, valid)
	}
	for _, c := range []struct{ in, rule string }{
		{"", ruleLength},
		{short, ruleLength},
		{"3526-" + valid[5:], ruleSymbol},
		{withLetter(0), ruleLayout},
		{cteModel, ruleModel},
	} {
		_, err := mdfekey.Format(c.in)
		wantError(t, err, brasilinterface.KindInvalidInput, "mdfeKey.format", c.rule)
		_, err = mdfekey.Parse(c.in)
		wantError(t, err, brasilinterface.KindInvalidInput, "mdfeKey.parse", c.rule)
	}
}

func TestGetInfo(t *testing.T) {
	t.Parallel()
	got, err := mdfekey.GetInfo(valid)
	want := mdfekey.Info{
		Uf: "35", YearMonth: period, Issuer: "47300005000101", Model: "58", Series: "001", Number: "000000001",
		EmissionType: "1", NumericCode: "00000001", CheckDigit: "4",
	}
	if err != nil || got != want {
		t.Errorf("GetInfo(valid) = %+v, %v; want %+v", got, err, want)
	}
	_, err = mdfekey.GetInfo(badDigit)
	wantError(t, err, brasilinterface.KindInvalidCheckDigit, "mdfeKey.getInfo", ruleCheck)
	_, err = mdfekey.GetInfo(cteModel)
	wantError(t, err, brasilinterface.KindInvalidInput, "mdfeKey.getInfo", ruleModel)
	_, err = mdfekey.GetInfo(withLetter(0))
	wantError(t, err, brasilinterface.KindInvalidInput, "mdfeKey.getInfo", ruleLayout)
}

func TestBuild(t *testing.T) {
	t.Parallel()
	base := fields()
	got, err := mdfekey.Build(&base)
	if err != nil || got != valid {
		t.Fatalf("Build(valid) = %q, %v; want %q", got, err, valid)
	}
	in := fields()
	in.Issuer, in.Series, in.NumericCode = "172.868.097-25", "920", "10000000"
	if got, err := mdfekey.Build(&in); err != nil || got != validSeries {
		t.Errorf("Build(series 920) = %q, %v; want %q", got, err, validSeries)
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
		in.EmissionType = "3"
		got, err := mdfekey.Build(&in)
		info, infoErr := mdfekey.GetInfo(got)
		if err != nil || infoErr != nil || info.Issuer != c.want {
			t.Errorf("Build(issuer %q) = %q, %v; issuer %q, want %q", c.issuer, got, err, info.Issuer, c.want)
		}
	}
}

func TestBuildNamesTheFirstField(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		field, rule string
		edit        func(*mdfekey.Input)
	}{
		{"uf", ruleUF, func(i *mdfekey.Input) { i.Uf = "20" }},
		{"yearMonth", ruleYearMonth, func(i *mdfekey.Input) { i.YearMonth = "2011-12" }},
		{"yearMonth", ruleYearMonth, func(i *mdfekey.Input) { i.YearMonth = "2026-00" }},
		{fieldIssuer, ruleIssuer, func(i *mdfekey.Input) { i.Issuer = "00000000000000" }},
		{fieldIssuer, ruleIssuer, func(i *mdfekey.Input) { i.Issuer = "00117286809725" }},
		{fieldIssuer, ruleIssuer, func(i *mdfekey.Input) { i.Issuer = "000ABCDEFGHIJK" }},
		{fieldSeries, ruleDigits, func(i *mdfekey.Input) { i.Series = "" }},
		{fieldSeries, ruleDigits, func(i *mdfekey.Input) { i.Series = "1000" }},
		{"number", ruleDigits, func(i *mdfekey.Input) { i.Number = "0" }},
		{"number", ruleDigits, func(i *mdfekey.Input) { i.Number = "1234567890" }},
		{"emissionType", ruleEmission, func(i *mdfekey.Input) { i.EmissionType = "4" }},
		{"emissionType", ruleEmission, func(i *mdfekey.Input) { i.EmissionType = "" }},
		{"numericCode", ruleNumeric, func(i *mdfekey.Input) { i.NumericCode = "x" }},
		{"uf", ruleUF, func(i *mdfekey.Input) { i.Uf = "20"; i.Number = "0" }},
		{fieldSeries, ruleSeries, func(i *mdfekey.Input) { i.Issuer = padded }},
		{fieldSeries, ruleSeries, func(i *mdfekey.Input) { i.Issuer = padded; i.Series = "919" }},
		{fieldSeries, ruleSeries, func(i *mdfekey.Input) { i.Issuer = padded; i.Series = "970" }},
		{fieldSeries, ruleSeries, func(i *mdfekey.Input) { i.Series = "920" }},
		{fieldSeries, ruleSeries, func(i *mdfekey.Input) { i.Series = "969"; i.EmissionType = "3" }},
	} {
		in := fields()
		c.edit(&in)
		_, err := mdfekey.Build(&in)
		wantError(t, err, brasilinterface.KindInvalidArgument, "mdfeKey.build", c.rule)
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
	_, err := mdfekey.Build(nil)
	var e *brasilinterface.Error
	if !errors.As(err, &e) || e.Rule != "mdfeKey.R11" || e.Field != "fields" {
		t.Fatalf("Build(nil) = %v, want mdfeKey.R11 on fields", err)
	}
}
