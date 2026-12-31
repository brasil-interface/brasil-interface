// Package xmltree reads XML into a tree with encoding/xml. What that parser lets pass and XML does not is refused here
// (receivedInvoice.R5).
package xmltree

import (
	"encoding/xml"
	"errors"
	"io"
	"slices"
	"strings"
	"unicode/utf8"
)

const (
	xmlns = "xmlns"
	// What keeps a hostile text from taking minutes (receivedInvoice.R5).
	maxNamespaces = 1000
	maxQuotes     = 2000
	maxDepth      = 100
	// The longest name of a namespace, in characters: each element and attribute is found by it.
	maxNamespace = 256
	// xmlNamespace is what the prefix xml has with no declaration. A namespace is a name, and nothing is opened there.
	xmlNamespace = "http:" + "//www.w3.org/XML/1998/namespace"
)

// errNotWellFormed never leaves the package: Parse says only that it has no root.
var errNotWellFormed = errors.New("not well-formed")

// Element is an element of the tree.
type Element struct {
	name     xml.Name
	attrs    []xml.Attr
	children []*Element
	text     []byte
}

// open is an element whose end has not come, and the namespaces declared in it.
type open struct {
	element    *Element
	namespaces []string
}

// reader builds the tree. The first of stack is no element: its child is the root.
type reader struct {
	stack []open
	// inScope counts the open elements that declare each namespace.
	inScope map[string]int
	started bool
}

// hostile reports whether text is over a limit. It counts in the text itself, before the parser reads it.
func hostile(text string, maxTags int) bool {
	if strings.Count(text, "<") > maxTags || strings.Count(text, xmlns) > maxNamespaces {
		return true
	}
	for more := true; more; {
		var part string
		part, text, more = strings.Cut(text, "<")
		if len(part) > maxQuotes && strings.Count(part, `"`)+strings.Count(part, "'") > maxQuotes {
			return true
		}
	}
	return false
}

// Parse is the root of text, or false for text that is not well-formed, has a DOCTYPE, or is over a limit: more than
// maxTags "<" is one. The text is UTF-8, whatever encoding it declares, and one U+FEFF at its start is skipped.
func Parse(text string, maxTags int) (*Element, bool) {
	if hostile(text, maxTags) {
		return nil, false
	}
	d := xml.NewDecoder(strings.NewReader(strings.TrimPrefix(text, "\ufeff")))
	d.CharsetReader = func(_ string, input io.Reader) (io.Reader, error) { return input, nil }
	document := &Element{}
	r := &reader{stack: []open{{element: document}}, inScope: map[string]int{xmlNamespace: 1}}
	if r.readAll(d) != nil || len(document.children) != 1 {
		return nil, false
	}
	return document.children[0], true
}

func (r *reader) readAll(d *xml.Decoder) error {
	for {
		token, err := d.Token()
		if errors.Is(err, io.EOF) {
			return nil
		}
		if err == nil {
			err = r.take(token)
		}
		if err != nil {
			return err
		}
	}
}

// take adds a token to the tree. The decoder itself checks that each end is the one of its start.
func (r *reader) take(token xml.Token) error {
	first := !r.started
	r.started = true
	switch t := token.(type) {
	case xml.StartElement:
		return r.start(t)
	case xml.EndElement:
		r.end()
	case xml.CharData:
		return r.characters(t)
	case xml.ProcInst:
		if t.Target == "xml" && !first {
			return errNotWellFormed
		}
	case xml.Directive: // a DOCTYPE, before any entity in it is read
		return errNotWellFormed
	default: // a comment
	}
	return nil
}

func (r *reader) top() open {
	return r.stack[len(r.stack)-1]
}

func (r *reader) end() {
	for _, namespace := range r.top().namespaces {
		r.inScope[namespace]--
	}
	r.stack = r.stack[:len(r.stack)-1]
}

func (r *reader) characters(t xml.CharData) error {
	if len(r.stack) == 1 && strings.Trim(string(t), " \t\r\n") != "" {
		return errNotWellFormed // text out of the root
	}
	element := r.top().element
	element.text = append(element.text, t...)
	return nil
}

// start adds an element.
func (r *reader) start(t xml.StartElement) error {
	if len(r.stack) > maxDepth { // the first is no element
		return errNotWellFormed
	}
	namespaces, ok := declarations(t.Attr)
	if !ok {
		return errNotWellFormed
	}
	for _, namespace := range namespaces {
		if utf8.RuneCountInString(namespace) > maxNamespace {
			return errNotWellFormed
		}
		r.inScope[namespace]++
	}
	if !r.declared(t.Name) || slices.ContainsFunc(t.Attr, func(a xml.Attr) bool { return !r.declared(a.Name) }) {
		return errNotWellFormed
	}
	element := &Element{name: t.Name, attrs: t.Attr}
	parent := r.top().element
	parent.children = append(parent.children, element)
	r.stack = append(r.stack, open{element, namespaces})
	return nil
}

// declared reports whether the namespace of a name is declared, or is none. The decoder gives an undeclared prefix as
// if it were a namespace.
func (r *reader) declared(name xml.Name) bool {
	return name.Space == "" || name.Space == xmlns || r.inScope[name.Space] > 0
}

// declarations are the namespaces that attributes declare. It gives false for an attribute that comes twice, and for a
// prefix of no namespace.
func declarations(attrs []xml.Attr) ([]string, bool) {
	var found []string
	seen := make(map[xml.Name]bool, len(attrs))
	for _, attr := range attrs {
		if attr.Name.Space == xmlns || attr.Name == (xml.Name{Local: xmlns}) {
			found = append(found, attr.Value)
		}
		if attr.Name.Space == xmlns && attr.Value == "" {
			return nil, false
		}
		seen[attr.Name] = true
	}
	return found, len(seen) == len(attrs)
}

// Is reports whether the element has this namespace and name.
func (e *Element) Is(namespace, name string) bool {
	return e.name.Space == namespace && e.name.Local == name
}

// Attribute is the value of an attribute of no namespace, or nil.
func (e *Element) Attribute(name string) *string {
	for _, attr := range e.attrs {
		if attr.Name == (xml.Name{Local: name}) {
			return &attr.Value
		}
	}
	return nil
}

// Children are the child elements with this namespace and name.
func (e *Element) Children(namespace, name string) []*Element {
	var found []*Element
	for _, child := range e.children {
		if child.Is(namespace, name) {
			found = append(found, child)
		}
	}
	return found
}

// At is the element at a path of child names, or nil when e is nil or a step is absent or comes twice.
func (e *Element) At(namespace string, path ...string) *Element {
	for _, name := range path {
		if e == nil {
			return nil
		}
		found := e.Children(namespace, name)
		if len(found) != 1 {
			return nil
		}
		e = found[0]
	}
	return e
}

// Text is all the text and CDATA of the element, without comments. It is empty for nil and for an element with a child
// element.
func (e *Element) Text() string {
	if e == nil || len(e.children) > 0 {
		return ""
	}
	return string(e.text)
}
