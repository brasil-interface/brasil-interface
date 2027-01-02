// Package phone validates, formats and generates Brazilian phone numbers under the Anatel numbering plan: a
// 2-digit DDD and a fixed (8 digits) or mobile (9 digits) subscriber number. Generate returns test data only:
// it can belong to a real person.
package phone

import (
	"crypto/rand"
	"io"
	"maps"
	"slices"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/check"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const (
	fnFormat = "phone.format"
	fnParse  = "phone.parse"
	fnRemove = "phone.removeInternationalDialingCode"
)

// The kinds of subscriber the code names (phone.R17). The third one is scm.
const (
	landline = "landline"
	mobile   = "mobile"
)

// Separators are ( ) - and space (C-NORM-3). A + is never one: it is accepted only as the +55 of phone.R9.
var shape = &norm.Shape{
	Rule: "phone.R1", SymbolRule: "phone.R2",
	Separators: "()- ", Alphabet: check.Decimal, Lengths: []int{10, 11},
}

// ddds are the 67 DDD codes in ascending order, so a draw by index is uniform.
var ddds = slices.Sorted(maps.Keys(areaCodes))

// services are the series of CNG service numbers (phone.R15).
var services = []string{"300", "303", "500", "800", "900"}

// GenerateOption configures Generate.
type GenerateOption func(*generateOptions)

type generateOptions struct {
	formatted bool
}

// WithFormatted returns the masked form DD 9NNNN-NNNN instead of the 11 digits (phone.R12).
func WithFormatted(on bool) GenerateOption {
	return func(o *generateOptions) { o.formatted = on }
}

// IsValid reports whether v is a valid phone number: a DDD from the table and a subscriber with a prefix that
// holds before or after 1 March 2027 (phone.R1 to phone.R6, phone.R8, phone.R17). It never fails because of the
// value; a bad value gives false. IsValidAsOf checks one day.
func IsValid(v string) bool {
	return validKind(v, "") != ""
}

// IsValidAsOf is IsValid with only the prefixes that hold on date, YYYY-MM-DD (phone.R19). It returns
// invalid_argument for a bad date, whatever v is.
func IsValidAsOf(v, date string) (bool, error) {
	if err := checkDate("phone.isValid", date); err != nil {
		return false, err
	}
	return validKind(v, date) != "", nil
}

// IsValidLandline reports whether v is a valid fixed number (phone.R13).
func IsValidLandline(v string) bool {
	return validKind(v, "") == landline
}

// IsValidLandlineAsOf is IsValidLandline with only the prefixes that hold on date, YYYY-MM-DD (phone.R19). It
// returns invalid_argument for a bad date, whatever v is.
func IsValidLandlineAsOf(v, date string) (bool, error) {
	if err := checkDate("phone.isValidLandline", date); err != nil {
		return false, err
	}
	return validKind(v, date) == landline, nil
}

// IsValidMobile reports whether v is a valid mobile number (phone.R14).
func IsValidMobile(v string) bool {
	return validKind(v, "") == mobile
}

// IsValidMobileAsOf is IsValidMobile with only the prefixes that hold on date, YYYY-MM-DD (phone.R19). It returns
// invalid_argument for a bad date, whatever v is.
func IsValidMobileAsOf(v, date string) (bool, error) {
	if err := checkDate("phone.isValidMobile", date); err != nil {
		return false, err
	}
	return validKind(v, date) == mobile, nil
}

// IsValidService reports whether v is a CNG service number: 10 digits after trim and separators, in series 300,
// 303, 500, 800 or 900 (phone.R15). There is no DDD check, and a 3-digit utility code is not one (phone.R16).
func IsValidService(v string) bool {
	s, ok := norm.Canonical(v, shape)
	return ok && len(s) == 10 && slices.Contains(services, s[:3])
}

// Format returns DD NNNN-NNNN (8-digit subscriber) or DD NNNNN-NNNN (9 digits). It checks the shape and the
// subscriber rule, not the DDD (phone.R10). It returns invalid_input otherwise.
func Format(v string) (string, error) {
	s, err := shapeOK(fnFormat, v)
	if err != nil {
		return "", err
	}
	return mask(s), nil
}

// Parse returns the canonical form (digits only, DDD and subscriber) of a value that passes the shape and
// subscriber checks of Format, without the DDD check (phone.R11). It returns invalid_input otherwise.
func Parse(v string) (string, error) {
	return shapeOK(fnParse, v)
}

// RemoveInternationalDialingCode removes a leading +55 and the blanks after it (phone.R9). Any other value comes
// back trimmed and unchanged. It returns invalid_input for an empty value, or one with nothing after +55.
func RemoveInternationalDialingCode(v string) (string, error) {
	t, ok := norm.Bounded(v)
	if !ok || t == "" {
		return "", norm.Fail(brasilinterface.KindInvalidInput, fnRemove, "", "phone.R9", "value is empty or too long")
	}
	if !strings.HasPrefix(t, "+55") {
		return t, nil
	}
	rest := norm.Trim(t[len("+55"):])
	if rest == "" {
		return "", norm.Fail(brasilinterface.KindInvalidInput, fnRemove, "", "phone.R9", "nothing after +55")
	}
	return rest, nil
}

// Generate returns a random valid mobile number: a DDD from the table and a subscriber starting with 9
// (phone.R12). It is canonical unless WithFormatted(true). Test data only.
func Generate(opts ...GenerateOption) string {
	return generateWith(rand.Reader, opts...)
}

// generateWith is Generate with the random source injected, so a test can script the draws.
func generateWith(r io.Reader, opts ...GenerateOption) string {
	o := norm.Options(opts)
	s := pickDDD(r) + "9" + check.Chars(r, 8, check.Decimal)
	if o.formatted {
		return mask(s)
	}
	return s
}

// pickDDD draws one DDD uniformly: two digits give 00 to 99, and a draw of 67 or more is redrawn.
func pickDDD(r io.Reader) string {
	for {
		d := check.Chars(r, 2, check.Decimal)
		if n := int(d[0]-'0')*10 + int(d[1]-'0'); n < len(ddds) {
			return ddds[n]
		}
	}
}

// shapeOK is the canonical form of v when it passes the shape and the subscriber rule, or invalid_input for fn
// otherwise. It does not check the DDD (phone.R10).
func shapeOK(fn, v string) (string, error) {
	s, err := norm.Require(fn, v, shape)
	if err != nil {
		return "", err
	}
	if kindOf(s, "") == "" {
		rule := "phone.R5"
		if len(s) == 11 {
			rule = "phone.R4"
		}
		return "", norm.Fail(brasilinterface.KindInvalidInput, fn, "", rule, "subscriber shape is wrong")
	}
	return s, nil
}

// validKind is the kind of subscriber of v when v is a valid phone number on date: a DDD from the table and a
// prefix that holds. It is empty otherwise.
func validKind(v, date string) string {
	s, ok := norm.Canonical(v, shape)
	if !ok {
		return ""
	}
	if _, known := areaCodes[s[:2]]; !known {
		return ""
	}
	return kindOf(s, date)
}

// kindOf is the kind of subscriber of s, or empty when no prefix fits (phone.R4, phone.R5, phone.R18). Only the
// prefixes that hold on date count, or every prefix when date is empty (phone.R17). s is canonical: 10 digits for a
// landline, 11 for the rest.
func kindOf(s, date string) string {
	for _, r := range subscribers {
		if (r.kind == landline) == (len(s) == 10) && strings.HasPrefix(s[2:], r.prefix) && r.holds(date) {
			return r.kind
		}
	}
	return ""
}

// holds reports whether the row is in force on date. Every row counts when date is empty.
func (r subscribersRow) holds(date string) bool {
	return date == "" || r.validFrom <= date && (r.validUntil == "" || date <= r.validUntil)
}

// checkDate returns invalid_argument when date is not a real day in the form YYYY-MM-DD (phone.R19).
func checkDate(fn, date string) error {
	if _, ok := calendar.Parse(date); !ok {
		return norm.Fail(brasilinterface.KindInvalidArgument, fn, "asOf", "C-OPT-2", "asOf is not a date")
	}
	return nil
}

// mask is the display form: DD NNNN-NNNN for a fixed number, DD NNNNN-NNNN for a mobile one (phone.R10).
func mask(s string) string {
	if len(s) == 10 {
		return check.Mask("dd dddd-dddd", s)
	}
	return check.Mask("dd ddddd-dddd", s)
}
