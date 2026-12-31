// Package cnestype checks and looks up the 39 CNES health facility type codes from the Ministério da Saúde Open
// Data API (/cnes/tipounidades). A code is 1 or 2 ASCII digits; 1-digit values are left-zero-padded to 2 digits
// (DEC-750).
package cnestype

import (
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// Info is the record of a CNES health facility type code (cnesType.R3): the canonical 2-digit code and the
// verbatim description from Ministério da Saúde.
type Info struct {
	Code        string `json:"code"`
	Description string `json:"description"`
}

// IsValid reports whether v is one of the 39 CNES facility type codes (cnesType.R2). A malformed value is false.
func IsValid(v string) bool {
	_, ok := Get(v)
	return ok
}

// Get returns the record of a CNES facility type code, false when v does not satisfy R1 or R2 (C-NULL-1).
// Get never fails.
func Get(v string) (Info, bool) {
	c, ok := norm.Bounded(v)
	if !ok || (len(c) != 1 && len(c) != 2) || !norm.Digits(c) {
		return Info{}, false
	}
	if len(c) == 1 {
		c = "0" + c
	}
	i := slices.IndexFunc(cnesType, func(r cnesTypeRow) bool { return r.code == c })
	if i < 0 {
		return Info{}, false
	}
	r := cnesType[i]
	return Info{Code: r.code, Description: r.description}, true
}

// List returns all 39 CNES facility types in ascending code order (cnesType.R4).
func List() []Info {
	out := make([]Info, 0, len(cnesType))
	for i := range cnesType {
		out = append(out, Info{Code: cnesType[i].code, Description: cnesType[i].description})
	}
	return out
}
