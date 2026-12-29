// Package documentscan finds the valid CPFs and CNPJs in a text, and masks them (documentScan.R1 to R10).
package documentscan

import (
	"strings"
	"unicode/utf8"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// maxRunes is the longest text, in code points (documentScan.R1).
const maxRunes = 1_000_000

// cpfShape and cnpjShape are the candidates of R2 and R3. A is an ASCII letter or digit, D an ASCII digit, and each
// separator may be left out.
const (
	cpfShape  = "DDD.DDD.DDD-DD"
	cnpjShape = "AA.AAA.AAA/AAAA-DD"
	cnpjMask  = "**.***.***/****-**" // R9: no source gives a CNPJ mask (DEC-403)
)

// DocumentMatch is a CPF or CNPJ that Find found in a text.
type DocumentMatch struct {
	// Type is cpf or cnpj.
	Type string `json:"type"`
	// Value is the canonical form: 11 digits, or 14 characters in upper case.
	Value string `json:"value"`
	// Start is the position of the first character, in code points, from zero.
	Start int `json:"start"`
	// End is the position right after the last character, in code points.
	End int `json:"end"`
}

// candidate is a valid document of a text, with its place as byte offsets.
type candidate struct {
	kind     string
	value    string
	from, to int
}

// Find lists the valid CPFs and CNPJs in a text, in text order (documentScan.R7). A document written in another form,
// such as with spaces, is not found, and about 1 in 100 other 11-digit numbers passes as a CPF.
// It is invalid_input when text is not valid UTF-8 or is over 1,000,000 code points.
func Find(text string) ([]DocumentMatch, error) {
	if err := checkText("documentScan.find", text); err != nil {
		return nil, err
	}
	found := scan(text)
	out := make([]DocumentMatch, 0, len(found))
	n, at := 0, 0 // n is the code points before byte at
	for _, c := range found {
		start := n + utf8.RuneCountInString(text[at:c.from])
		n = start + utf8.RuneCountInString(text[c.from:c.to])
		at = c.to
		out = append(out, DocumentMatch{Type: c.kind, Value: c.value, Start: start, End: n})
	}
	return out, nil
}

// Mask returns the text with each valid CPF as ***.ddd.ddd-** and each valid CNPJ as **.***.***/****-**. The rest does
// not change (documentScan.R8 to R10). It is invalid_input as Find is.
func Mask(text string) (string, error) {
	if err := checkText("documentScan.mask", text); err != nil {
		return "", err
	}
	var out []byte
	at := 0
	for _, c := range scan(text) {
		out = append(out, text[at:c.from]...)
		if c.kind == "cnpj" {
			out = append(out, cnpjMask...)
		} else {
			masked, _ := cpf.Format(c.value, cpf.WithObfuscate(true))
			out = append(out, masked...)
		}
		at = c.to
	}
	return string(append(out, text[at:]...)), nil
}

// checkText is invalid_input for fn when text is not valid UTF-8 or is over 1,000,000 code points (documentScan.R1).
func checkText(fn, text string) error {
	if !utf8.ValidString(text) {
		return norm.Fail(brasilinterface.KindInvalidInput, fn, "", "documentScan.R1", "text is not valid UTF-8")
	}
	if utf8.RuneCountInString(text) > maxRunes {
		return norm.Fail(
			brasilinterface.KindInvalidInput, fn, "", "documentScan.R1", "text is over 1,000,000 code points",
		)
	}
	return nil
}

// scan returns the valid candidates of text, left to right. At each position a CNPJ is tried before a CPF, and a
// refused candidate moves the search on by one byte (R5, R6). Multi-byte characters never match, since their bytes
// are not ASCII.
func scan(text string) []candidate {
	var found []candidate
	for i := 0; i < len(text); {
		kind, end := matchAt(text, i)
		if end < 0 {
			i++
			continue
		}
		value, ok := check(kind, text[i:end])
		if !ok {
			i++
			continue
		}
		found = append(found, candidate{kind: kind, value: value, from: i, to: end})
		i = end
	}
	return found
}

// matchAt is the kind of the candidate that starts at i, and its end, or -1 as the end when there is none. The left
// border is checked here (R4).
func matchAt(text string, i int) (kind string, end int) {
	if i > 0 && norm.ASCIIAlnum(rune(text[i-1])) {
		return "", -1
	}
	if end = fits(text, i, cnpjShape); end >= 0 {
		return "cnpj", end
	}
	return "cpf", fits(text, i, cpfShape)
}

// fits is the end of the candidate of shape that starts at i, or -1 when the text does not have that shape there. The
// right border is checked here (R4).
func fits(text string, i int, shape string) int {
	j := i
	for k := range len(shape) {
		if j = take(text, j, shape[k]); j < 0 {
			return -1
		}
	}
	if j < len(text) && norm.ASCIIAlnum(rune(text[j])) {
		return -1
	}
	return j
}

// take is the position after the character that shape letter c matches at j, or -1 when the text has none there. A
// separator is optional: it is taken when the text has it, and j stays when it does not.
func take(text string, j int, c byte) int {
	switch {
	case c == '.' || c == '/' || c == '-':
		if j < len(text) && text[j] == c {
			return j + 1
		}
		return j
	case j < len(text) && fitsClass(c, text[j]):
		return j + 1
	}
	return -1
}

// fitsClass reports whether b is a character of the shape letter c: a digit for D, a letter or digit for A.
func fitsClass(c, b byte) bool {
	if c == 'D' {
		return '0' <= b && b <= '9'
	}
	return norm.ASCIIAlnum(rune(b))
}

// check is the canonical form of raw and whether the area accepts it. A CNPJ of only zeros does not count (R5).
func check(kind, raw string) (string, bool) {
	if kind == "cpf" {
		v, _ := cpf.Parse(raw)
		return v, cpf.IsValid(v)
	}
	v, _ := cnpj.Parse(raw)
	return v, cnpj.IsValid(v) && strings.Trim(v, "0") != ""
}
