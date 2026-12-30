// Package ctekey validates, formats, parses, inspects and builds the access key of a CT-e, a GTV-e or a CT-e OS: 44
// characters, 43 and a check digit, with the model 57, 64 or 67. From July 2026, positions 7 to 18 may be letters.
// Format and Parse check the shape only.
package ctekey

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/transportkey"

var kind = transportkey.New("cteKey", map[string]string{"57": "134578", "64": "1278", "67": "1578"}, 2009)

// Info is the result of GetInfo: the fields of a valid CT-e access key (cteKey.R6, R7).
type Info transportkey.Fields

// Input holds the fields Build takes (cteKey.R11).
type Input transportkey.Input

// IsValid reports whether v is a CT-e access key: 44 characters, the layout (cteKey.R4), a model of 57, 64 or 67
// (cteKey.R5) and the check digit (cteKey.R6) right.
func IsValid(v string) bool {
	return transportkey.IsValid(kind, v)
}

// Format groups the 44 characters in fours, separated by spaces (cteKey.R9). It checks the shape only.
func Format(v string) (string, error) {
	return transportkey.Format(kind, v)
}

// Parse returns the 44-character canonical form (cteKey.R10). It checks the shape only.
func Parse(v string) (string, error) {
	return transportkey.Parse(kind, v)
}

// GetInfo returns the fields of a valid CT-e access key. A wrong shape is invalid_input; a wrong check digit is
// invalid_check_digit (cteKey.R6).
func GetInfo(v string) (Info, error) {
	f, err := transportkey.GetInfo(kind, v)
	return Info(f), err
}

// Build returns the CT-e access key of in, with its check digit (cteKey.R11). The first field that breaks its rule is
// invalid_argument with that rule. A nil in is refused by cteKey.R11.
func Build(in *Input) (string, error) {
	return transportkey.Build(kind, (*transportkey.Input)(in))
}
