// Package mdfekey validates, formats, parses, inspects and builds the access key of an MDF-e: 44 characters, 43 and a
// check digit, with the model 58. From July 2026, positions 7 to 18 may be letters. Format and Parse check the shape
// only.
package mdfekey

import (
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/transportkey"
)

// model is the only model of an MDF-e. Its record has no model field, so Build sets it.
const model = "58"

var kind = transportkey.New("mdfeKey", map[string]string{model: "123"}, 2012)

// Info is the result of GetInfo: the fields of a valid MDF-e access key (mdfeKey.R6, R7).
type Info transportkey.Fields

// Input holds the fields Build takes (mdfeKey.R11). An MDF-e key has no model in its record.
type Input struct {
	Uf           string `json:"uf"`
	YearMonth    string `json:"yearMonth"`
	Issuer       string `json:"issuer"`
	Series       string `json:"series"`
	Number       string `json:"number"`
	EmissionType string `json:"emissionType"`
	NumericCode  string `json:"numericCode"`
}

// IsValid reports whether v is an MDF-e access key: 44 characters, the layout (mdfeKey.R4), the model 58 (mdfeKey.R5)
// and the check digit (mdfeKey.R6) right.
func IsValid(v string) bool {
	return transportkey.IsValid(kind, v)
}

// Format groups the 44 characters in fours, separated by spaces (mdfeKey.R9). It checks the shape only.
func Format(v string) (string, error) {
	return transportkey.Format(kind, v)
}

// Parse returns the 44-character canonical form (mdfeKey.R10). It checks the shape only.
func Parse(v string) (string, error) {
	return transportkey.Parse(kind, v)
}

// GetInfo returns the fields of a valid MDF-e access key. A wrong shape is invalid_input; a wrong check digit is
// invalid_check_digit (mdfeKey.R6).
func GetInfo(v string) (Info, error) {
	f, err := transportkey.GetInfo(kind, v)
	return Info(f), err
}

// Build returns the MDF-e access key of in, with its check digit (mdfeKey.R11). The first field that breaks its rule
// is invalid_argument with that rule. A nil in is refused by mdfeKey.R11, and a series that does not fit the issuer by
// mdfeKey.R18.
func Build(in *Input) (string, error) {
	if in == nil {
		return transportkey.Build(kind, nil)
	}
	key, err := transportkey.Build(kind, &transportkey.Input{
		Uf:           in.Uf,
		YearMonth:    in.YearMonth,
		Issuer:       in.Issuer,
		Model:        model,
		Series:       in.Series,
		Number:       in.Number,
		EmissionType: in.EmissionType,
		NumericCode:  in.NumericCode,
	})
	if err != nil {
		return "", err
	}
	if !seriesFits(in.Issuer, key) {
		return "", norm.Fail(
			brasilinterface.KindInvalidArgument, "mdfeKey.build", "series", "mdfeKey.R18", "series does not fit issuer",
		)
	}
	return key, nil
}

// seriesFits reports whether the series of key is one of a company, or of a person: 920 to 969, or any in the emission
// type 3 (mdfeKey.R18). The series has 3 digits, so comparing the text compares the numbers.
func seriesFits(issuer, key string) bool {
	series := key[22:25]
	reserved := "920" <= series && series <= "969"
	if cnpj.IsValid(issuer) {
		return !reserved
	}
	return reserved || key[34] == '3'
}
