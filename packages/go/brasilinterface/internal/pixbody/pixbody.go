// Package pixbody reads the JSON bodies the Pix API sends to a webhook (pixPayment and pixAutomatic). It sends nothing.
package pixbody

import (
	"encoding/json"
	"io"
	"regexp"
	"strings"
	"unicode/utf8"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// maxRunes is the longest body, in code points, counted on the raw text (documentScan.R1 counts the same way).
const maxRunes = 1_000_000

// amountShape is an amount in reais as the API writes it: 1 to 10 digits, a point and two places.
var amountShape = regexp.MustCompile(`^\d{1,10}\.\d{2}$`)

// Node is a JSON object of the body.
type Node map[string]any

// Reader reads a body. It keeps the first thing that is wrong and reads nothing after it, as pixfields.Reader does. A
// body that is not the right JSON, and a field that is read and is wrong, break the rule of the reader.
type Reader struct {
	fn   string
	rule string
	err  error
}

// New reads the body of fn. rule is the rule of a wrong shape, such as "pixPayment.R5".
func New(fn, rule string) *Reader {
	return &Reader{fn: fn, rule: rule}
}

// Err is the error of the first wrong thing, or nil.
func (r *Reader) Err() error {
	return r.err
}

// Bad records what as the first wrong thing, under rule, if none is yet.
func (r *Reader) Bad(what, rule string) {
	if r.err == nil {
		r.err = norm.Fail(brasilinterface.KindInvalidInput, r.fn, "", rule, "bad "+what)
	}
}

// Parse is the body as a JSON object. Text that is not JSON, or whose value is not an object, breaks the rule, and so
// does a body of more than 1,000,000 code points.
func (r *Reader) Parse(body string) Node {
	if utf8.RuneCountInString(body) > maxRunes {
		r.Bad("body", r.rule)
		return nil
	}
	return r.Object(decode(body), "body")
}

// decode is the JSON value of text, or nil when text is not one (RFC 8259). It is strict: no NaN or Infinity, no
// comment, no trailing comma, no second value, and no invalid UTF-8, which the JSON reader would otherwise replace.
func decode(text string) any {
	if !utf8.ValidString(text) {
		return nil
	}
	dec := json.NewDecoder(strings.NewReader(text))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return nil
	}
	if _, err := dec.Token(); err != io.EOF {
		return nil
	}
	return v
}

// Object is v as a JSON object. An array, or any other value, breaks the rule as what.
func (r *Reader) Object(v any, what string) Node {
	node, ok := v.(map[string]any)
	if !ok {
		r.Bad(what, r.rule)
	}
	return node
}

// Child is the object at name in node. It is empty when the field is absent or null.
func (r *Reader) Child(node Node, name string) Node {
	if node[name] == nil {
		return nil
	}
	return r.Object(node[name], name)
}

// List is the objects of the list at name, and whether there is a list. A list that is absent or null is none. A value
// that is not a list breaks rule, and an item that is not an object breaks the rule of the reader.
func (r *Reader) List(node Node, name, rule string) ([]Node, bool) {
	if node[name] == nil {
		return nil, false
	}
	list, ok := node[name].([]any)
	if !ok {
		r.Bad(name, rule)
		return nil, false
	}
	items := make([]Node, len(list))
	for i, item := range list {
		items[i] = r.Object(item, name)
	}
	return items, true
}

// Optional is the text at name, or nil when the field is absent or null. Text that is empty, or not text, breaks the
// rule of the reader.
func (r *Reader) Optional(node Node, name string) *string {
	v := node[name]
	if v == nil {
		return nil
	}
	s, ok := v.(string)
	if !ok || s == "" {
		r.Bad(name, r.rule)
		return nil
	}
	return &s
}

// Text is the text at name, which must be there.
func (r *Reader) Text(node Node, name string) string {
	s := r.Optional(node, name)
	if s == nil {
		r.Bad(name, r.rule)
		return ""
	}
	return *s
}

// Amount is the amount in reais at name, as it comes, which must be there.
func (r *Reader) Amount(node Node, name string) string {
	s := r.Text(node, name)
	if !amountShape.MatchString(s) {
		r.Bad(name, r.rule)
	}
	return s
}

// OptionalAmount is the amount in reais at name, as it comes, or nil when the field is absent or null.
func (r *Reader) OptionalAmount(node Node, name string) *string {
	s := r.Optional(node, name)
	if s != nil && !amountShape.MatchString(*s) {
		r.Bad(name, r.rule)
	}
	return s
}
