package eval

import (
	"cmp"
	"errors"
	"maps"
	"math"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
)

// recordArg reads one record argument, T being its Go type. Each <domain>_registry.go declares its own.
type recordArg[T any] struct {
	// fields are the record's fields in the spec's order.
	fields []string
	// optional are the fields that may be absent or null.
	optional []string
	// ints are the optional integer fields (*int64 in Go).
	ints []string
	// rule is the rule a record that is not an object breaks, and a field that is missing or wrong type.
	rule string
	// fieldRules are the rules of the fields that have their own.
	fieldRules map[string]string
	// read builds the record from the text of each field, nil when it is not given.
	read func(text []*string) T
	// readWithInts builds the record when it also has optional integer fields.
	readWithInts func(text []*string, ints []*int64) T
	// check is the library's error for the record.
	check func(in T) error
}

// recordArgName is the argument name a record that is not an object is reported under.
const recordArgName = "fields"

// arg is argument i. The checks run in the spec's order: a key the record does not declare is C-OPT-1, then the first
// field that is missing or null (when required) or not text breaks the record's rule. A library rule on an earlier
// field still wins over that one, so the answer is the first failing field.
func (r recordArg[T]) arg(a []any, i int) (T, error) {
	var none T
	if i >= len(a) {
		return none, errors.New("missing argument")
	}
	rec, ok := a[i].(map[string]any)
	if !ok {
		return none, invalidArgError{field: recordArgName, rule: r.rule, message: msgFieldsNotObject}
	}
	if key, unknown := r.unknownKey(rec); unknown {
		return none, invalidArgError{field: key, rule: ruleUnknownOption, message: msgUnknownField}
	}
	text, nums, first := r.values(rec)
	var in T
	if r.readWithInts != nil {
		in = r.readWithInts(text, nums)
	} else {
		in = r.read(text)
	}
	if first < 0 {
		return in, nil
	}
	return in, r.fault(in, first)
}

// unknownKey is the first key of rec, in sorted order, that the record does not declare. The keys are matched
// exactly: decoding into a struct would also match "pixkey" to pixKey.
func (r recordArg[T]) unknownKey(rec map[string]any) (string, bool) {
	for _, key := range slices.Sorted(maps.Keys(rec)) {
		if !slices.Contains(r.fields, key) {
			return key, true
		}
	}
	return "", false
}

// fault is the error of a record whose first failing field is first: the library's error when that error names an
// earlier field, else the record's own.
func (r recordArg[T]) fault(in T, first int) error {
	var lib *brasilinterface.Error
	if errors.As(r.check(in), &lib) && slices.Index(r.fields, lib.Field) < first {
		return lib
	}
	field := r.fields[first]
	return invalidArgError{field: field, rule: cmp.Or(r.fieldRules[field], r.rule), message: "bad " + field}
}

// values is the text and optional integer value of each field, and the index of the first field that
// breaks the record's rule, or -1 when none does.
func (r recordArg[T]) values(rec map[string]any) (text []*string, nums []*int64, first int) {
	text = make([]*string, len(r.fields))
	if len(r.ints) > 0 {
		nums = make([]*int64, len(r.fields))
	}
	first = -1
	for k, name := range r.fields {
		if r.readField(k, name, rec[name], text, nums) && first < 0 {
			first = k
		}
	}
	return text, nums, first
}

func (r recordArg[T]) readField(k int, name string, value any, text []*string, nums []*int64) bool {
	if slices.Contains(r.ints, name) {
		n, bad := r.readIntField(name, value)
		nums[k] = n
		return bad
	}
	if s, ok := value.(string); ok {
		text[k] = &s
		return false
	}
	return value != nil || !slices.Contains(r.optional, name)
}

func (r recordArg[T]) readIntField(name string, value any) (*int64, bool) {
	if value == nil {
		return nil, !slices.Contains(r.optional, name)
	}
	if n, ok := jsonInt(value); ok {
		return &n, false
	}
	return nil, true
}

// jsonInt converts a JSON number (decoded as float64) to int64, saturating finite whole floats outside int64.
func jsonInt(value any) (int64, bool) {
	f, ok := value.(float64)
	if !ok || math.IsInf(f, 0) || f != math.Trunc(f) {
		return 0, false
	}
	switch {
	case f >= math.MaxInt64:
		return math.MaxInt64, true
	case f <= math.MinInt64:
		return math.MinInt64, true
	}
	return int64(f), true
}

// orEmpty is the text of s, or "" when s is absent.
func orEmpty(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
