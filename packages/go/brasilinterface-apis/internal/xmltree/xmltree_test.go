package xmltree_test

import (
	"fmt"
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
		if _, ok := xmltree.Parse(text, 1<<20); ok != want {
			t.Errorf("Parse(%s) = %v", text, ok)
		}
	}
}

func TestTheTreeIsReadByNamespace(t *testing.T) {
	t.Parallel()
	root, ok := xmltree.Parse(`<a xmlns="u" xmlns:x="v" i="1" x:j="2"><b>1<!-- 9 --><![CDATA[2]]>3</b><x:b/>`+
		`<c><d>4</d></c><e/><e/></a>`, 100)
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

// Each limit alone, at its last good value and one more (receivedInvoice.R5).
func TestParseRefusesWhatIsOverALimit(t *testing.T) {
	t.Parallel()
	attributes := func(count int) string {
		var all strings.Builder
		for i := range count {
			_, _ = fmt.Fprintf(&all, " a%d='1'", i)
		}
		return "<a" + all.String() + "/>"
	}
	for name, c := range map[string]struct {
		most int
		text func(int) string
	}{
		"tags":       {1500, func(n int) string { return "<a>" + strings.Repeat("<b/>", n-2) + "</a>" }},
		"namespaces": {1000, func(n int) string { return "<a>" + strings.Repeat("xmlns", n) + "</a>" }},
		"quotes":     {2000, func(n int) string { return "<a>'" + strings.Repeat(`"`, n-1) + "</a>" }},
		"attributes": {1000, attributes},
		"namespace":  {256, func(n int) string { return "<a xmlns='" + strings.Repeat("ç", n) + "'/>" }},
		"depth":      {100, func(n int) string { return strings.Repeat("<a>", n) + strings.Repeat("</a>", n) }},
	} {
		if _, ok := xmltree.Parse(c.text(c.most), 1500); !ok {
			t.Errorf("%s: %d are refused", name, c.most)
		}
		if _, ok := xmltree.Parse(c.text(c.most+1), 1500); ok {
			t.Errorf("%s: %d are read", name, c.most+1)
		}
	}
}

// A hostile text of the full 16 MiB takes the time to count in it, and the worst that is read is quick.
func TestParseIsQuick(t *testing.T) {
	t.Parallel()
	const size = 1 << 24
	namespace := strings.Repeat("u", 256)
	for name, text := range map[string]string{
		"tags":     strings.Repeat("<", size),
		"names":    strings.Repeat("xmlns ", size/6),
		"quotes":   strings.Repeat(`"`, size),
		"elements": "<a xmlns:x='" + namespace + "'>" + strings.Repeat("<x:b/>", 149_998) + "</a>",
		"namespace": "<a xmlns:x='" + strings.Repeat(namespace, 1<<14) + "'>" +
			strings.Repeat("<b"+strings.Repeat(" x:c=''", 1000)+"/>", 998) + "</a>",
	} {
		began := time.Now()
		_, _ = xmltree.Parse(text, 150_000)
		if took := time.Since(began); took > 5*time.Second {
			t.Errorf("%s took %v", name, took)
		}
	}
}
