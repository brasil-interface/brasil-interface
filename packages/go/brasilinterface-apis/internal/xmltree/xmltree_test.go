package xmltree_test

import (
	"strings"
	"testing"
	"time"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/xmltree"
)

// What encoding/xml itself lets pass is refused, and what only looks like it is not (receivedInvoice.R5).
func TestParseTakesOnlyWellFormedText(t *testing.T) {
	t.Parallel()
	for text, want := range map[string]bool{
		`<a/>`:                                   true,
		"\ufeff" + `<?xml version="1.0"?><a/>`:   true,
		"\ufeff\ufeff<a/>":                       false,
		` <!-- c --><?p?><a/><!-- c --> ` + "\n": true,
		`<?xml version="1.0" encoding="x"?><a/>`: true,
		``:                                       false,
		`<!-- c -->`:                             false,
		` <?xml version="1.0"?><a/>`:             false,
		`<a><?xml version="1.0"?></a>`:           false,
		`<a/><b/>`:                               false,
		`<a/>text`:                               false,
		`text<a/>`:                               false,
		`<!DOCTYPE a><a/>`:                       false,
		`<!doctype a><a/>`:                       false,
		`<a>&b;</a>`:                             false,
		`<a>&#231;&amp;</a>`:                     true,
		`<a b="1" b="2"/>`:                       false,
		`<a b="1" c="2"/>`:                       true,
		`<x:a/>`:                                 false,
		`<a x:b="1"/>`:                           false,
		`<a xmlns:x=""/>`:                        false,
		`<a xmlns=""/>`:                          true,
		`<x:a xmlns:x="u"/>`:                     true,
		`<a xmlns:x="u"><x:b x:c="1" c="1"/></a>`: true,
		`<a><b xmlns:x="u"/><x:b/></a>`:           false,
		`<a><b xmlns:x="x"/><x:b/></a>`:           false,
		`<a xmlns="u"><b xmlns="u"/><c/></a>`:     true,
		`<a xml:lang="pt"/>`:                      true,
		`<a>`:                                     false,
		`<a></b>`:                                 false,
		`<a b=c/>`:                                false,
	} {
		if _, ok := xmltree.Parse(text); ok != want {
			t.Errorf("Parse(%s) = %v", text, ok)
		}
	}
}

func TestTheTreeIsReadByNamespace(t *testing.T) {
	t.Parallel()
	root, ok := xmltree.Parse(`<a xmlns="u" xmlns:x="v" i="1" x:j="2"><b>1<!-- 9 --><![CDATA[2]]>3</b><x:b/>` +
		`<c><d>4</d></c><e/><e/></a>`)
	if !ok {
		t.Fatal("it is not read")
	}
	if !root.Is("u", "a") || root.Is("v", "a") || root.Is("u", "b") {
		t.Errorf("root = %+v", root)
	}
	wantTexts(t, root)
	if len(root.Children("u", "e")) != 2 || root.At("u", "e") != nil || root.At("v", "b") == nil {
		t.Error("the children are not told apart")
	}
}

func wantTexts(t *testing.T, root *xmltree.Element) {
	t.Helper()
	if i := root.Attribute("i"); i == nil || *i != "1" || root.Attribute("j") != nil {
		t.Errorf("attributes = %v, %v", i, root.Attribute("j"))
	}
	for path, want := range map[string]string{"b": "123", "c d": "4", "c": "", "e": "", "z d": "", "z": ""} {
		if got := root.At("u", strings.Fields(path)...).Text(); got != want {
			t.Errorf("%s = %q; want %q", path, got, want)
		}
	}
}

// A hostile reply of the full 16 MiB takes no more than the time to read it.
func TestParseIsLinear(t *testing.T) {
	t.Parallel()
	for name, text := range map[string]string{
		"comments": "<a>" + strings.Repeat("a<!---->", 1<<18) + "</a>",
		"deep":     strings.Repeat("<a>", 1<<18) + strings.Repeat("</a>", 1<<18),
		"spaces":   strings.Repeat(`<a xmlns:x="u">`, 1<<16) + strings.Repeat("</a>", 1<<16),
	} {
		began := time.Now()
		if _, ok := xmltree.Parse(text); !ok || time.Since(began) > 10*time.Second {
			t.Errorf("%s = %v after %v", name, ok, time.Since(began))
		}
	}
}
