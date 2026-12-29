// Package pixfields is what the Pix requests share: the reader of their fields, and the JSON text and amounts they are
// written with (pixCharge, pixPayment and pixAutomatic). It sends nothing.
package pixfields

import (
	"cmp"
	"fmt"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

var (
	moneyShape = regexp.MustCompile(`^(0|[1-9]\d{0,9})(?:\.(\d{1,2}))?$`) // pixCharge.R5
	escaper    = strings.NewReplacer(`\`, `\\`, `"`, `\"`)
)

// Quote is text as a JSON string. It has no control character, so only " and \ take a backslash (pixCharge.R3).
func Quote(s string) string {
	return `"` + escaper.Replace(s) + `"`
}

// Money is an amount in hundredths as a JSON string with two places.
func Money(n int64) string {
	return fmt.Sprintf(`"%d.%02d"`, n/100, n%100)
}

// Cents is v in hundredths: no sign, no leading zero, one or two places, above zero (pixCharge.R5). False when v is not
// one.
func Cents(v string) (int64, bool) {
	m := moneyShape.FindStringSubmatch(v)
	if m == nil {
		return 0, false
	}
	// The places, padded with zeros to two.
	n, _ := strconv.ParseInt(m[1]+(m[2] + "00")[:2], 10, 64)
	return n, n > 0
}

// Reader reads the fields of a request in the order the caller asks. It keeps the first field that is wrong and reads
// nothing after it, so the caller checks Err once, at the end (C-ERR-3, C-ERR-4).
type Reader struct {
	fn      string
	shape   string
	control string
	err     error
}

// New reads the fields of fn. shape is the rule of a field that is not text, such as pixCharge.R3. control is the
// rule a control character breaks, or "" for the rule of the field.
func New(fn, shape, control string) *Reader {
	return &Reader{fn: fn, shape: shape, control: control}
}

// Err is the error of the first wrong field, or nil.
func (r *Reader) Err() error {
	return r.err
}

// Wrong records field as the first wrong one, if none is yet (C-ERR-3, C-ERR-4).
func (r *Reader) Wrong(field, rule string) {
	if r.err == nil {
		r.err = norm.Fail(brasilinterface.KindInvalidArgument, r.fn, field, rule, "bad "+field)
	}
}

// Valid reports whether v is valid UTF-8. A value that is not is not text (C-NORM-1): it breaks the shape rule, and
// is never copied.
func (r *Reader) Valid(field, v string) bool {
	if !utf8.ValidString(v) {
		r.Wrong(field, r.shape)
		return false
	}
	return true
}

// Positive is the amount v in hundredths, above zero. A wrong amount is recorded under rule.
func (r *Reader) Positive(field, rule, v string) int64 {
	if !r.Valid(field, v) {
		return 0
	}
	n, ok := Cents(v)
	if !ok {
		r.Wrong(field, rule)
	}
	return n
}

// Text is a text of 1 to limit code points, as a JSON string, with no control character. A control character breaks
// the control rule when there is one, else rule.
func (r *Reader) Text(field, rule string, limit int, s string) string {
	if !r.Valid(field, s) {
		return ""
	}
	if n := utf8.RuneCountInString(s); n < 1 || n > limit {
		r.Wrong(field, rule)
		return ""
	}
	if strings.ContainsFunc(s, unicode.IsControl) {
		r.Wrong(field, cmp.Or(r.control, rule))
		return ""
	}
	return Quote(s)
}

// Member is the member "key":"text" and a comma, or nothing when v is nil, because the field is absent.
func (r *Reader) Member(key, field, rule string, limit int, v *string) string {
	if v == nil {
		return ""
	}
	return `"` + key + `":` + r.Text(field, rule, limit, *v) + ","
}

// Document is the payer's CPF or CNPJ, without its mask, as the member "cpf" or "cnpj". A value that is neither breaks
// rule.
func (r *Reader) Document(id, rule string) string {
	if !r.Valid("payerTaxId", id) {
		return ""
	}
	if cpf.IsValid(id) {
		c, _ := cpf.Parse(id)
		return `"cpf":"` + c + `"`
	}
	if cnpj.IsValid(id) {
		c, _ := cnpj.Parse(id)
		return `"cnpj":"` + c + `"`
	}
	r.Wrong("payerTaxId", rule)
	return ""
}

// Choice is v when it is one of codes. Any other value breaks rule.
func (r *Reader) Choice(field, rule string, codes []string, v string) string {
	if !r.Valid(field, v) {
		return ""
	}
	if !slices.Contains(codes, v) {
		r.Wrong(field, rule)
		return ""
	}
	return v
}
