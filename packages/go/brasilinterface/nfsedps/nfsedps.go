// Package nfsedps builds, validates and parses the 45-character National Standard NFS-e DPS identifier (TSIdDPS,
// valid for v1.01 and v1.02; DEC-453).
package nfsedps

import (
	"fmt"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/check"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

var shape = &norm.Shape{
	Rule:       "nfseDps.R1",
	Separators: " ",
	Upper:      true,
	Alphabet:   check.AlnumUpper,
	Lengths:    []int{45},
}

// IdInput holds the fields for BuildId (nfseDps.R3).
type IdInput struct {
	MunicipalityCode string `json:"municipalityCode"`
	InscType         string `json:"inscType"`
	Insc             string `json:"insc"`
	Series           string `json:"series"`
	Number           string `json:"number"`
}

// IdInfo is the result of ParseId: the fields of a valid NFS-e DPS identifier (nfseDps.R2).
type IdInfo struct {
	MunicipalityCode string `json:"municipalityCode"`
	InscType         string `json:"inscType"`
	Insc             string `json:"insc"`
	Series           string `json:"series"`
	Number           string `json:"number"`
}

// IsValidId reports whether v is a valid 45-character NFS-e DPS identifier (nfseDps.R1).
func IsValidId(v string) bool {
	c, ok := norm.Canonical(v, shape)
	return ok && layoutOK(c)
}

// ParseId parses a valid 45-character DPS identifier into its fields (nfseDps.R1, nfseDps.R2).
func ParseId(v string) (IdInfo, error) {
	c, ok := norm.Canonical(v, shape)
	if !ok || !layoutOK(c) {
		return IdInfo{}, norm.Fail(
			brasilinterface.KindInvalidInput, "nfseDps.parseId", "", "nfseDps.R1", "invalid NFS-e DPS identifier",
		)
	}
	inscType := c[10:11]
	insc := c[11:25]
	if inscType == "1" {
		insc = c[14:25]
	}
	return IdInfo{
		MunicipalityCode: c[3:10],
		InscType:         inscType,
		Insc:             insc,
		Series:           c[25:30],
		Number:           c[30:45],
	}, nil
}

func padInsc(tp, doc string) (string, error) {
	switch tp {
	case "1":
		if len(doc) != 11 || !norm.Digits(doc) {
			return "", invalidBuild("invalid CPF insc")
		}
		return "000" + doc, nil
	case "2":
		if len(doc) != 14 || !allAlnumUpper(doc) {
			return "", invalidBuild("invalid CNPJ insc")
		}
		return doc, nil
	default:
		return "", invalidBuild("invalid inscType")
	}
}

func validDigitsLen(s string, minLen, maxLen int) bool {
	return len(s) >= minLen && len(s) <= maxLen && norm.Digits(s)
}

// BuildId builds a 45-character NFS-e DPS identifier from its fields (nfseDps.R1, nfseDps.R3).
func BuildId(in *IdInput) (string, error) {
	if in == nil {
		return "", invalidBuild("missing fields")
	}
	mun := norm.Trim(in.MunicipalityCode)
	tp := norm.Trim(in.InscType)
	doc := norm.Upper(in.Insc)
	ser := norm.Trim(in.Series)
	num := norm.Trim(in.Number)

	if !validDigitsLen(mun, 7, 7) {
		return "", invalidBuild("invalid municipalityCode")
	}
	paddedInsc, err := padInsc(tp, doc)
	if err != nil {
		return "", err
	}
	if !validDigitsLen(ser, 1, 5) || !validDigitsLen(num, 1, 15) {
		return "", invalidBuild("invalid series or number")
	}

	return fmt.Sprintf("DPS%s%s%s%05s%015s", mun, tp, paddedInsc, ser, num), nil
}

func layoutOK(c string) bool {
	if c[:3] != "DPS" || !norm.Digits(c[3:10]) || !norm.Digits(c[25:45]) {
		return false
	}
	switch c[10] {
	case '1':
		return c[11:14] == "000" && norm.Digits(c[14:25])
	case '2':
		return true
	default:
		return false
	}
}

func allAlnumUpper(s string) bool {
	for i := range len(s) {
		b := s[i]
		if (b < '0' || b > '9') && (b < 'A' || b > 'Z') {
			return false
		}
	}
	return true
}

func invalidBuild(msg string) error {
	return norm.Fail(brasilinterface.KindInvalidInput, "nfseDps.buildId", "", "nfseDps.R3", msg)
}
