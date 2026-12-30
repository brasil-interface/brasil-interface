// Package nferejection checks and looks up the NF-e/NFC-e SEFAZ status and rejection codes (cStat) from the
// bundled table of 1,113 rows (MOC 7.0 Anexo I and in-force NTs through 2026-12-24). A code is three or four
// digits; spaces are optional.
package nferejection

import (
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/check"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const rule1 = "nfeRejection.R1"

// shape is the normalisation of R1. Only the space is a separator (C-NORM-3); any other character is invalid.
var shape = &norm.Shape{
	Rule: rule1, SymbolRule: rule1, AlphabetRule: rule1,
	Separators: " ", Alphabet: check.Decimal, Lengths: []int{3, 4},
}

// Info is the record of an NF-e cStat code (nfeRejection.R3): the code, category, official message and
// optional fix guidance.
type Info struct {
	Code     string  `json:"code"`
	Category string  `json:"category"`
	Message  string  `json:"message"`
	Fix      *string `json:"fix"`
}

// IsValid reports whether v is one of the 1,113 codes in the bundled table (nfeRejection.R2). A false result
// can also mean a newer SEFAZ code not yet in the bundled table. A malformed value is false.
func IsValid(v string) bool {
	_, ok := Get(v)
	return ok
}

// Get returns the record of a code, false when v is not in the bundled table (C-NULL-1). A false result can
// also mean a newer SEFAZ code not yet in the bundled table. Get never fails.
func Get(v string) (Info, bool) {
	c, ok := norm.Canonical(v, shape)
	if !ok {
		return Info{}, false
	}
	i := slices.IndexFunc(nfeRejection, func(r nfeRejectionRow) bool { return r.code == c })
	if i < 0 {
		return Info{}, false
	}
	r := nfeRejection[i]
	return Info{
		Code: r.code, Category: r.category, Message: r.message, Fix: norm.Optional(r.fix),
	}, true
}
