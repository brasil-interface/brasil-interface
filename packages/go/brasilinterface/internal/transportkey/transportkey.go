// Package transportkey is the access key that the CT-e and the MDF-e share: the NF-e layout (R1 to R6) and the build of
// R11 to R17. A domain package passes its name, its models with their emission types, and its first year.
package transportkey

import (
	"regexp"
	"strconv"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/check"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const mask = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd"

// uf is one of the 27 IBGE codes of the states (R12). It is not norm.UF, which trims and folds, and a build takes no
// trimming.
var uf = regexp.MustCompile(`^(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])$`)

// yearMonth is YYYY-MM with a month from 01 to 12 (R13). The year is checked against the first year separately. \d is
// ASCII in Go's regexp.
var yearMonth = regexp.MustCompile(`^20\d{2}-(?:0[1-9]|1[012])$`)

// Kind is what a key of one domain has of its own. Both domains number their rules the same way (R1 to R17).
type Kind struct {
	domain string
	// models maps each model to its emission types, as digits (R5, R16). An emission type list is never empty.
	models    map[string]string
	firstYear int
	shape     *norm.Shape
}

// New is the kind of the domain: its name, its models with their emission types, and its first year (R13).
func New(domain string, models map[string]string, firstYear int) Kind {
	return Kind{domain: domain, models: models, firstYear: firstYear, shape: &norm.Shape{
		Rule: domain + ".R4", SymbolRule: domain + ".R2", LengthRule: domain + ".R1",
		Separators: " ", Upper: true, Alphabet: check.AlnumUpper, Lengths: []int{44},
	}}
}

// Fields are the fields of a key, by position (R7). Each is text, so a field that is absent is "".
type Fields struct {
	Uf           string `json:"uf"`
	YearMonth    string `json:"yearMonth"`
	Issuer       string `json:"issuer"`
	Model        string `json:"model"`
	Series       string `json:"series"`
	Number       string `json:"number"`
	EmissionType string `json:"emissionType"`
	NumericCode  string `json:"numericCode"`
	CheckDigit   string `json:"checkDigit"`
}

// Input holds the fields Build takes (R11). Each is text, and Build never trims it.
type Input struct {
	Uf           string `json:"uf"`
	YearMonth    string `json:"yearMonth"`
	Issuer       string `json:"issuer"`
	Model        string `json:"model"`
	Series       string `json:"series"`
	Number       string `json:"number"`
	EmissionType string `json:"emissionType"`
	NumericCode  string `json:"numericCode"`
}

// IsValid reports whether v is a key of k: 44 characters, the layout (R4), a model of k (R5) and the check digit (R6).
func IsValid(k Kind, v string) bool {
	c, rule := k.canonical(v)
	return rule == "" && checkOK(c)
}

// Format groups the 44 characters in fours, separated by spaces (R9). It checks the shape only.
func Format(k Kind, v string) (string, error) {
	c, err := k.canonicalOrErr(k.domain+".format", v)
	if err != nil {
		return "", err
	}
	return check.Mask(mask, c), nil
}

// Parse returns the 44-character canonical form (R10). It checks the shape only.
func Parse(k Kind, v string) (string, error) {
	return k.canonicalOrErr(k.domain+".parse", v)
}

// GetInfo returns the fields of a valid key. A wrong shape is invalid_input; a wrong check digit is invalid_check_digit
// (R6).
func GetInfo(k Kind, v string) (Fields, error) {
	fn := k.domain + ".getInfo"
	c, err := k.canonicalOrErr(fn, v)
	if err != nil {
		return Fields{}, err
	}
	if !checkOK(c) {
		return Fields{}, norm.Fail(
			brasilinterface.KindInvalidCheckDigit, fn, "", k.domain+".R6", "check digit does not match",
		)
	}
	return Fields{
		Uf:           c[0:2],
		YearMonth:    "20" + c[2:4] + "-" + c[4:6],
		Issuer:       c[6:20],
		Model:        c[20:22],
		Series:       c[22:25],
		Number:       c[25:34],
		EmissionType: c[34:35],
		NumericCode:  c[35:43],
		CheckDigit:   c[43:44],
	}, nil
}

// Build returns the key of in with its check digit (R11). The first field that breaks its rule, in the order of the
// key, is the error: invalid_argument with that rule, on the field's spec name.
// A nil in is R11.
func Build(k Kind, in *Input) (string, error) {
	if in == nil {
		return "", norm.Fail(
			brasilinterface.KindInvalidArgument, k.domain+".build", "fields", k.domain+".R11", "fields is nil",
		)
	}
	issuer := issuerOf(in.Issuer)
	if field, rule := k.fault(in, issuer); rule != "" {
		return "", norm.Fail(
			brasilinterface.KindInvalidArgument, k.domain+".build", field, k.domain+"."+rule, "bad "+field,
		)
	}
	body := in.Uf + in.YearMonth[2:4] + in.YearMonth[5:] + issuer + in.Model + pad(in.Series, 3) +
		pad(in.Number, 9) + in.EmissionType + in.NumericCode
	return body + strconv.Itoa(check.KeyCheckDigit(body)), nil
}

// canonical is the 44 characters of v, or "" and the rule v breaks: R1 for the length, R2 for a symbol, R4 for a
// letter or digit in the wrong place, and R5 for a model of no kind.
func (k Kind) canonical(v string) (c, rule string) {
	c, ok := norm.Canonical(v, k.shape)
	switch {
	case !ok:
		return "", norm.Reason(v, k.shape)
	case !layoutOK(c):
		return "", k.domain + ".R4"
	case k.models[c[20:22]] == "":
		return "", k.domain + ".R5"
	}
	return c, ""
}

func (k Kind) canonicalOrErr(fn, v string) (string, error) {
	c, rule := k.canonical(v)
	if rule != "" {
		return "", norm.Fail(brasilinterface.KindInvalidInput, fn, "", rule, "value has the wrong shape")
	}
	return c, nil
}

// fault is the field of in that breaks its rule first, in the order of the key, and the rule without its domain
// (R11). Both are "" when none does. issuer is the issuer as issuerOf reads it.
func (k Kind) fault(in *Input, issuer string) (field, rule string) {
	switch {
	case !uf.MatchString(in.Uf):
		return "uf", "R12"
	// The year is 4 digits with a 20 prefix, so comparing the text compares the years.
	case !yearMonth.MatchString(in.YearMonth) || in.YearMonth[:4] < strconv.Itoa(k.firstYear):
		return "yearMonth", "R13"
	case issuer == "":
		return "issuer", "R14"
	case k.models[in.Model] == "":
		return "model", "R5"
	}
	return k.tailFault(in)
}

// tailFault is the first of the series, the number, the emission type and the numeric code that breaks its rule
// (R15 to R17), or "" when none does.
func (k Kind) tailFault(in *Input) (field, rule string) {
	switch {
	case !digits(in.Series, 1, 3):
		return "series", "R15"
	case !digits(in.Number, 1, 9) || strings.Trim(in.Number, "0") == "":
		return "number", "R15"
	case len(in.EmissionType) != 1 || !strings.Contains(k.models[in.Model], in.EmissionType):
		return "emissionType", "R16"
	case !digits(in.NumericCode, 8, 8):
		return "numericCode", "R17"
	}
	return "", ""
}

// issuerOf is the 14 characters of an issuer: a CNPJ, or a CPF after three zeros, which is also accepted already in
// that form. It is "" when the value is neither, or when it is a CNPJ of all zeros (R14).
func issuerOf(v string) string {
	if cnpj.IsValid(v) {
		c, _ := cnpj.Parse(v)
		if strings.Trim(c, "0") == "" {
			return ""
		}
		return c
	}
	person := v
	if len(v) == 14 && strings.HasPrefix(v, "000") && norm.Digits(v) {
		person = v[3:]
	}
	if !cpf.IsValid(person) {
		return ""
	}
	c, _ := cpf.Parse(person)
	return "000" + c
}

// layoutOK reports whether positions 1-6 and 19-44 are digits (R4). Positions 7-18 are letters or digits, which the
// alphabet already allows.
func layoutOK(c string) bool {
	return norm.Digits(c[:6]) && norm.Digits(c[18:])
}

// checkOK reports whether position 44 is the check digit of the first 43 characters (R6).
func checkOK(c string) bool {
	return check.Value(c[43]) == check.KeyCheckDigit(c[:43])
}

// digits reports whether s is between lo and hi ASCII digits (C-NORM-4).
func digits(s string, lo, hi int) bool {
	return lo <= len(s) && len(s) <= hi && norm.Digits(s)
}

// pad is s with zeros on the left, up to n characters (R15).
func pad(s string, n int) string {
	return strings.Repeat("0", n-len(s)) + s
}
