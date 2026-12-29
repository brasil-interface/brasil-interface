package eval

import (
	"errors"
	"maps"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
)

// recordArg reads one record argument, T being its Go type. Each <domain>_registry.go declares its own.
type recordArg[T any] struct {
	// fields are the record's fields in the spec's order. All are text.
	fields []string
	// optional are the fields that may be absent or null.
	optional []string
	// rule is the rule a record that is not an object breaks, and a field that is missing or not text.
	rule string
	// read builds the record from the text of each field, nil when it is not given.
	read func(text []*string) T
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
		return none, invalidArgError{field: recordArgName, rule: r.rule, message: "fields is not an object"}
	}
	if key, unknown := r.unknownKey(rec); unknown {
		return none, invalidArgError{field: key, rule: ruleUnknownOption, message: "unknown field"}
	}
	text, first := r.texts(rec)
	in := r.read(text)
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
	return invalidArgError{field: r.fields[first], rule: r.rule, message: "bad " + r.fields[first]}
}

// texts is the text of each field, nil when the field is not given or not text, and the index of the first field that
// breaks the record's rule, or -1 when none does.
func (r recordArg[T]) texts(rec map[string]any) (text []*string, first int) {
	text = make([]*string, len(r.fields))
	first = -1
	for k, name := range r.fields {
		value := rec[name]
		s, ok := value.(string)
		if ok {
			text[k] = &s
		} else if first < 0 && (value != nil || !slices.Contains(r.optional, name)) {
			first = k
		}
	}
	return text, first
}

// orEmpty is the text of s, or "" when s is absent.
func orEmpty(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}
