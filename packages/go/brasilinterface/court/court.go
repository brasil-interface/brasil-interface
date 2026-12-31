// Package court looks up the 107 J.TR court codes of the CNJ case number, with the name and acronym of each court. The
// dot, the hyphen and the spaces are optional.
package court

import (
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/check"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const ruleR4 = "court.R4"

var shape = &norm.Shape{
	Rule: ruleR4, SymbolRule: ruleR4, AlphabetRule: ruleR4,
	Separators: ".- ", Alphabet: check.Decimal, Lengths: []int{3},
}

// Info is a court or body (court.R6): Branch is the J, Court is the TR, and Code is both, with no separator.
type Info struct {
	Code    string `json:"code"`
	Branch  string `json:"branch"`
	Court   string `json:"court"`
	Acronym string `json:"acronym"`
	Name    string `json:"name"`
}

func toInfo(r *courtRow) Info {
	return Info{Code: r.code, Branch: r.branch, Court: r.court, Acronym: r.acronym, Name: r.name}
}

// IsValid reports whether v is one of the 107 codes, after R4 (R5). A malformed value is false.
func IsValid(v string) bool {
	_, ok := Get(v)
	return ok
}

// Get returns the court of a J.TR code, false when v is not one of the 107 codes (R6, C-NULL-1). Get never fails.
func Get(v string) (Info, bool) {
	c, ok := norm.Canonical(v, shape)
	if !ok {
		return Info{}, false
	}
	i := slices.IndexFunc(court, func(r courtRow) bool { return r.code == c })
	if i < 0 {
		return Info{}, false
	}
	return toInfo(&court[i]), true
}

// List returns the 107 courts and bodies, in ascending code order (R7).
func List() []Info {
	out := make([]Info, 0, len(court))
	for i := range court {
		out = append(out, toInfo(&court[i]))
	}
	return out
}
