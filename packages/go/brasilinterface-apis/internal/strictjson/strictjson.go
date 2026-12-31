// Package strictjson reads the JSON of a reply as it is written: keys match in the same letter case only, and a body
// that nests too deep, has a number that is too long or has a lone surrogate is refused (DEC-800, DEC-801).
package strictjson

import (
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"strings"
)

const (
	maxDepth  = 100
	maxNumber = 10_000
	hexDigits = "0123456789abcdefABCDEF"
)

var errLimits = errors.New("the body is over a limit, or has a lone surrogate")

// Unmarshal is json.Unmarshal with the rules of this package.
func Unmarshal(data []byte, v any) error {
	if !readable(data) {
		return errLimits
	}
	if json.Valid(data) { // the walk below reads valid JSON only; json.Unmarshal gives the error of any other
		w := walk{data: data, out: data}
		w.value(reflect.TypeOf(v))
		data = w.out
	}
	if err := json.Unmarshal(data, v); err != nil {
		return fmt.Errorf("read the JSON: %w", err)
	}
	return nil
}

// readable reports whether data is within the limits and has no lone surrogate.
func readable(data []byte) bool {
	depth, number, ok := 0, 0, true
	for at := 0; ok && at < len(data); {
		c := data[at]
		number = numberLength(number, c)
		depth += step(c)
		if c == '"' {
			at, ok = stringEnd(data, at)
		} else {
			at++
		}
		ok = ok && depth <= maxDepth && number <= maxNumber
	}
	return ok
}

// numberLength is the length of the number so far when c is the next character: 0 when c is not of a number.
func numberLength(length int, c byte) int {
	if (c >= '0' && c <= '9') || strings.IndexByte("-+.eE", c) >= 0 {
		return length + 1
	}
	return 0
}

// step is the change in depth c makes outside a string.
func step(c byte) int {
	switch c {
	case '[', '{':
		return 1
	case ']', '}':
		return -1
	default:
		return 0
	}
}

// stringEnd is the index after the string that opens at i, or the end of data. ok is false for a lone surrogate.
func stringEnd(data []byte, i int) (end int, ok bool) {
	for i++; i < len(data) && data[i] != '"'; i++ {
		if data[i] != '\\' {
			continue
		}
		switch {
		case isSurrogate(data[i:], "89abAB") && isSurrogate(data[min(i+6, len(data)):], "cdefCDEF"):
			i += 11
		case isSurrogate(data[i:], "89abcdefABCDEF"):
			return i, false
		default:
			i++
		}
	}
	return min(i+1, len(data)), true
}

// isSurrogate reports whether b starts with an escape \uDxxx whose second hex digit is one of second.
func isSurrogate(b []byte, second string) bool {
	return len(b) >= 6 && b[0] == '\\' && b[1] == 'u' && (b[2] == 'd' || b[2] == 'D') &&
		strings.IndexByte(second, b[3]) >= 0 && strings.IndexByte(hexDigits, b[4]) >= 0 &&
		strings.IndexByte(hexDigits, b[5]) >= 0
}

// walk goes over a valid JSON value next to the Go type it is read into. encoding/json matches keys in any letter
// case, so a key that differs from a field's only in case is blanked in a copy.
type walk struct {
	data, out []byte
	at        int
	copied    bool
}

func (w *walk) space() {
	for w.at < len(w.data) && strings.IndexByte(" \t\r\n,:", w.data[w.at]) >= 0 {
		w.at++
	}
}

// value walks one value read into t. A nil t is a value whose keys do not matter.
func (w *walk) value(t reflect.Type) {
	for t != nil && t.Kind() == reflect.Pointer {
		t = t.Elem()
	}
	w.space()
	switch w.data[w.at] {
	case '{':
		w.object(t)
	case '[':
		w.array(elem(t))
	case '"':
		w.at, _ = stringEnd(w.data, w.at)
	default:
		for w.at < len(w.data) && strings.IndexByte(" \t\r\n,]}", w.data[w.at]) < 0 {
			w.at++
		}
	}
}

// elem is the type of the items of a list or of the values of a map, or nil for any other type.
func elem(t reflect.Type) reflect.Type {
	if t == nil || (t.Kind() != reflect.Slice && t.Kind() != reflect.Map) {
		return nil
	}
	return t.Elem()
}

func (w *walk) array(item reflect.Type) {
	w.at++
	for w.space(); w.data[w.at] != ']'; w.space() {
		w.value(item)
	}
	w.at++
}

func (w *walk) object(t reflect.Type) {
	fields := fieldsOf(t)
	w.at++
	for w.space(); w.data[w.at] != '}'; w.space() {
		start := w.at
		w.at, _ = stringEnd(w.data, start)
		var key string
		_ = json.Unmarshal(w.data[start:w.at], &key) // a string of valid JSON always reads
		field, ok := fields[key]
		if !ok {
			field = elem(t)
			w.blankFold(fields, key, start+1, w.at-1)
		}
		w.value(field)
	}
	w.at++
}

// blankFold blanks the key at from to to when it matches a field in another letter case.
func (w *walk) blankFold(fields map[string]reflect.Type, key string, from, to int) {
	for name := range fields {
		if !strings.EqualFold(name, key) {
			continue
		}
		if !w.copied {
			w.out, w.copied = append([]byte(nil), w.data...), true
		}
		for i := from; i < to; i++ {
			w.out[i] = '_'
		}
		return
	}
}

// fieldsOf is the type of each field of a struct by its JSON key, or nil for any other type.
func fieldsOf(t reflect.Type) map[string]reflect.Type {
	if t == nil || t.Kind() != reflect.Struct {
		return nil
	}
	fields := make(map[string]reflect.Type, t.NumField())
	for i := range t.NumField() {
		f := t.Field(i)
		name, _, _ := strings.Cut(f.Tag.Get("json"), ",")
		if name == "" {
			name = f.Name
		}
		fields[name] = f.Type
	}
	return fields
}
