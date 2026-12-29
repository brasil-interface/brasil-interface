// Package pixcharge checks the txid of a Pix charge, builds the JSON body that creates one, and tells on which day a
// charge with a due date can still be paid (pixCharge.R1 to R19). It sends nothing.
package pixcharge

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/date"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixkey"
)

// ImmediateChargeInput holds the fields of an immediate charge. Optional fields are nil when not given.
type ImmediateChargeInput struct {
	// Receiver is the Pix key that receives (pixCharge.R4).
	Receiver string
	// Amount is the amount in reais, such as "37.00" (pixCharge.R5).
	Amount string
	// PayerTaxId is the CPF or CNPJ of the payer, masked or not (pixCharge.R6). It comes with PayerName.
	PayerTaxId *string
	// PayerName is the name of the payer, 1 to 200 characters (pixCharge.R7).
	PayerName *string
	// Expiration is the time to live in seconds (pixCharge.R8). Without it, one day.
	Expiration *string
	// Message is the text shown to the payer, 1 to 140 characters (pixCharge.R9).
	Message *string
}

// DueChargeInput holds the fields of a charge with a due date. Optional fields are nil when not given.
type DueChargeInput struct {
	// Receiver is the Pix key that receives (pixCharge.R4).
	Receiver string
	// Amount is the amount in reais, such as "123.45" (pixCharge.R5).
	Amount string
	// DueDate is the due date, YYYY-MM-DD (pixCharge.R10).
	DueDate string
	// PayerTaxId is the CPF or CNPJ of the payer, masked or not (pixCharge.R6).
	PayerTaxId string
	// PayerName is the name of the payer, 1 to 200 characters (pixCharge.R7).
	PayerName string
	// ValidityDays is for how many days after the due date it can be paid (pixCharge.R11). Without it, 30.
	ValidityDays *string
	// FineType is 1 for a fixed amount and 2 for a percent. It comes with FineValue (pixCharge.R12).
	FineType  *string
	FineValue *string
	// InterestType is 1 to 8: an amount or a percent, per day, month or year, in calendar or business days. It comes
	// with InterestValue (pixCharge.R13).
	InterestType  *string
	InterestValue *string
	// RebateType is 1 for a fixed amount and 2 for a percent. It comes with RebateValue (pixCharge.R14).
	RebateType  *string
	RebateValue *string
	// DiscountType is 1 and 2 for a fixed amount and a percent until DiscountDate, and 3 to 6 for each day of early
	// payment. It comes with DiscountValue (pixCharge.R15).
	DiscountType  *string
	DiscountValue *string
	// DiscountDate is the last day of a discount of type 1 or 2 (pixCharge.R15).
	DiscountDate *string
	// Message is the text shown to the payer, 1 to 140 characters (pixCharge.R9).
	Message *string
}

// GetLastPaymentDateOption configures GetLastPaymentDate.
type GetLastPaymentDateOption func(*options)

type options struct {
	uf *string
}

// WithUf also counts the holidays of the UF (pixCharge.R17). Without it only the national ones count.
func WithUf(uf string) GetLastPaymentDateOption {
	return func(o *options) { o.uf = &uf }
}

var (
	txidShape    = regexp.MustCompile(`^[0-9A-Za-z]{26,35}$`)
	moneyShape   = regexp.MustCompile(`^(0|[1-9]\d{0,9})(?:\.(\d{1,2}))?$`)
	secondsShape = regexp.MustCompile(`^\d{1,10}$`)
	daysShape    = regexp.MustCompile(`^\d{1,4}$`)
	escaper      = strings.NewReplacer(`\`, `\\`, `"`, `\"`)
	// lastDay is 9999-12-31, the last day a date can fall on (C-SIG-10).
	lastDay = calendar.Day(9999, 12, 31)
)

const (
	maxSeconds     = 2147483647
	defaultSeconds = 86400
	defaultDays    = 30
	// hundred is 100 percent, in hundredths of a percent.
	hundred = 10000
)

// IsValidTxid reports whether value is the txid of a charge: 26 to 35 letters and digits, upper and lower case
// apart, with no accent or separator (pixCharge.R1). Spaces at the ends are trimmed (C-NORM-2).
func IsValidTxid(value string) bool {
	txid, ok := norm.Bounded(value)
	return ok && txidShape.MatchString(txid)
}

// BuildImmediate is the JSON body of an immediate charge, for PUT /cob/{txid} or POST /cob of the Pix API
// (pixCharge.R3). It sends nothing. The error is invalid_argument for the first field, in the order of
// ImmediateChargeInput, that is wrong.
func BuildImmediate(in ImmediateChargeInput) (string, error) {
	const fn = "pixCharge.buildImmediate"
	r := reader{fn: fn}
	key := r.receiver(in.Receiver)
	value := r.positive("amount", "pixCharge.R5", in.Amount)
	payer := r.optionalPayer(in.PayerTaxId, in.PayerName)
	secs := r.whole("expiration", "pixCharge.R8", secondsShape, defaultSeconds, in.Expiration)
	if secs < 1 || secs > maxSeconds {
		r.wrong("expiration", "pixCharge.R8")
	}
	end := r.closing(key, in.Message)
	if r.err != nil {
		return "", r.err
	}
	return fmt.Sprintf(`{"calendario":{"expiracao":%d}%s,"valor":{"original":%s}%s`,
		secs, payer, money(value), end), nil
}

// BuildDue is the JSON body of a charge with a due date, for PUT /cobv/{txid} of the Pix API (pixCharge.R3). It sends
// nothing and has no clock: the PSP refuses a due date in the past. The error is invalid_argument for the first field,
// in the order of DueChargeInput, that is wrong, and for a nil in.
func BuildDue(in *DueChargeInput) (string, error) {
	const fn = "pixCharge.buildDue"
	r := reader{fn: fn}
	if in == nil {
		r.wrong("fields", "pixCharge.R3")
		return "", r.err
	}
	key := r.receiver(in.Receiver)
	value := r.positive("amount", "pixCharge.R5", in.Amount)
	due, ok := calendar.Parse(in.DueDate)
	if !ok {
		r.wrong("dueDate", "pixCharge.R10")
	}
	payer := r.payer(r.document(in.PayerTaxId), in.PayerName)
	days := r.whole("validityDays", "pixCharge.R11", daysShape, defaultDays, in.ValidityDays)
	fine := r.term("fine", "pixCharge.R12", "12", in.FineType, in.FineValue)
	interest := r.term("interest", "pixCharge.R13", "12345678", in.InterestType, in.InterestValue)
	rebate := r.term("rebate", "pixCharge.R14", "12", in.RebateType, in.RebateValue)
	if !rebate.below(value, "1") {
		r.wrong("rebateValue", "pixCharge.R14")
	}
	discount := r.term("discount", "pixCharge.R15", "123456", in.DiscountType, in.DiscountValue)
	if !discount.below(value, "134") {
		r.wrong("discountValue", "pixCharge.R15")
	}
	r.discountDate(discount, due, in.DiscountDate)
	end := r.closing(key, in.Message)
	if r.err != nil {
		return "", r.err
	}
	values := `"original":` + money(value) + fine.member("multa") + interest.member("juros") +
		rebate.member("abatimento") + discount.discountMember(in.DiscountDate)
	return fmt.Sprintf(`{"calendario":{"dataDeVencimento":%q,"validadeAposVencimento":%d}%s,"valor":{%s}%s`,
		in.DueDate, days, payer, values, end), nil
}

// GetLastPaymentDate is the last day a charge with a due date can be paid (pixCharge.R16). A due date that is not a
// business day moves to the next one, validityDays calendar days are counted from it, and the last day moves the same
// way. closedDays lists the holidays of the payer's city, which the library does not know. Pass nil for none. The
// errors are invalid_argument for a bad UF, validityDays or closedDays, invalid_input for a bad due date,
// unsupported for a UF whose holidays are on hold, and out_of_range past 9999-12-31.
func GetLastPaymentDate(
	dueDate string, validityDays int64, closedDays []string, opts ...GetLastPaymentDateOption,
) (string, error) {
	const fn = "pixCharge.getLastPaymentDate"
	scope, err := payerScope(fn, norm.Options(opts).uf)
	if err != nil {
		return "", err
	}
	if validityDays < 0 {
		return "", norm.Fail(
			brasilinterface.KindInvalidArgument, fn, "validityDays", "pixCharge.R18", "validityDays must be 0 or more",
		)
	}
	closed, err := closedSet(fn, closedDays)
	if err != nil {
		return "", err
	}
	due, ok := calendar.Parse(dueDate)
	if !ok {
		return "", norm.Fail(
			brasilinterface.KindInvalidInput, fn, "", "pixCharge.R18", "the due date is not a real day",
		)
	}
	last := payDay(due, validityDays, scope, closed)
	if last > lastDay {
		return "", norm.Fail(
			brasilinterface.KindOutOfRange, fn, "", "pixCharge.R19", "the last day is after 9999-12-31",
		)
	}
	iso, _ := calendar.ISO(last)
	return iso, nil
}

// payerScope is what the payer's business days are: the national holidays, and those of the UF when it is given
// (pixCharge.R17).
func payerScope(fn string, uf *string) ([]date.BusinessDayOption, error) {
	var scope []date.BusinessDayOption
	if uf != nil {
		code, err := norm.UF(fn, *uf)
		if err != nil {
			return nil, err
		}
		scope = append(scope, date.IsBusinessDayWithUf(code))
	}
	// A UF whose holidays are on hold is unsupported for every date: year 1 is the probe, as in legalDeadline.
	if _, err := date.IsBusinessDay("0001-01-01", scope...); err != nil {
		return nil, norm.Fail(
			brasilinterface.KindUnsupported, fn, "", "pixCharge.R17", "the holidays of this UF are on hold",
		)
	}
	return scope, nil
}

// closedSet is the set of closedDays, each a day that exists (pixCharge.R17).
func closedSet(fn string, closedDays []string) (map[int64]bool, error) {
	closed := make(map[int64]bool, len(closedDays))
	for _, s := range closedDays {
		d, ok := calendar.Parse(s)
		if !ok {
			return nil, norm.Fail(
				brasilinterface.KindInvalidArgument, fn, "closedDays", "pixCharge.R17",
				"closedDays must be a list of dates",
			)
		}
		closed[d] = true
	}
	return closed, nil
}

// payDay is the last day a charge due on due can be paid, counted from the first open day (pixCharge.R16). It is past
// 9999-12-31 when there is none.
func payDay(due, validityDays int64, scope []date.BusinessDayOption, closed map[int64]bool) int64 {
	first := openDay(due, scope, closed)
	// The count is checked before the sum, so a huge validityDays cannot overflow it (pixCharge.R19).
	if validityDays > lastDay-first {
		return lastDay + 1
	}
	return openDay(first+validityDays, scope, closed)
}

// openDay is the first day from day on that a charge can be paid: a business day of the payer's scope, and not one of
// the closed days (pixCharge.R16, R17). It is past 9999-12-31 when there is none. payerScope has checked the scope, so
// the error of IsBusinessDay cannot come.
func openDay(day int64, scope []date.BusinessDayOption, closed map[int64]bool) int64 {
	for ; day <= lastDay; day++ {
		iso, _ := calendar.ISO(day)
		if ok, _ := date.IsBusinessDay(iso, scope...); ok && !closed[day] {
			return day
		}
	}
	return day
}

// reader reads the fields of a charge in their order. It keeps the first field that is wrong: a read after that
// returns a zero value and changes nothing, so the caller checks err once, at the end.
type reader struct {
	fn  string
	err error
}

// wrong records field as the first wrong one, if none is yet (C-ERR-3, C-ERR-4).
func (r *reader) wrong(field, rule string) {
	if r.err == nil {
		r.err = norm.Fail(brasilinterface.KindInvalidArgument, r.fn, field, rule, "bad "+field)
	}
}

// receiver is the Pix key that receives, trimmed and quoted (pixCharge.R4).
func (r *reader) receiver(v string) string {
	if !pixkey.IsValid(v) {
		r.wrong("receiver", "pixCharge.R4")
		return ""
	}
	return quote(norm.Trim(v))
}

// positive is the amount v in hundredths, above zero (pixCharge.R5).
func (r *reader) positive(field, rule, v string) int64 {
	n, ok := cents(v)
	if !ok {
		r.wrong(field, rule)
	}
	return n
}

// whole is the whole number in v, which must have the shape, or standard when v is not given (pixCharge.R8, R11).
func (r *reader) whole(field, rule string, shape *regexp.Regexp, standard int64, v *string) int64 {
	if v == nil {
		return standard
	}
	if !shape.MatchString(*v) {
		r.wrong(field, rule)
		return 0
	}
	n, _ := strconv.ParseInt(*v, 10, 64)
	return n
}

// document is the payer's CPF or CNPJ, without its mask (pixCharge.R6).
func (r *reader) document(id string) string {
	if cpf.IsValid(id) {
		c, _ := cpf.Parse(id)
		return `"cpf":"` + c + `"`
	}
	if cnpj.IsValid(id) {
		c, _ := cnpj.Parse(id)
		return `"cnpj":"` + c + `"`
	}
	r.wrong("payerTaxId", "pixCharge.R6")
	return ""
}

// payer is the devedor object of a charge, its document already read (pixCharge.R7).
func (r *reader) payer(doc, name string) string {
	return `,"devedor":{` + doc + `,"nome":` + r.text("payerName", "pixCharge.R7", 200, name) + `}`
}

// optionalPayer is the payer of an immediate charge, which has its document and its name together or not at all. The
// document is read first, so a wrong document is named before a missing name (pixCharge.R6, R7).
func (r *reader) optionalPayer(id, name *string) string {
	if id == nil && name == nil {
		return ""
	}
	doc := ""
	if id != nil {
		doc = r.document(*id)
	}
	if id == nil || name == nil {
		r.wrong("payerName", "pixCharge.R7")
		return ""
	}
	return r.payer(doc, *name)
}

// text is a name or a message as a JSON string: valid UTF-8 (pixCharge.R3), 1 to limit code points, and no control
// character (pixCharge.R2).
func (r *reader) text(field, rule string, limit int, s string) string {
	if !utf8.ValidString(s) {
		r.wrong(field, "pixCharge.R3")
		return ""
	}
	if n := utf8.RuneCountInString(s); n < 1 || n > limit {
		r.wrong(field, rule)
		return ""
	}
	if strings.ContainsFunc(s, unicode.IsControl) {
		r.wrong(field, "pixCharge.R2")
		return ""
	}
	return quote(s)
}

// term reads the type and the value of a fine, an interest, a rebate or a discount, which come together or not at
// all. The type must be one of types (pixCharge.R12 to R15).
func (r *reader) term(name, rule, types string, typ, value *string) term {
	if typ == nil && value == nil {
		return term{}
	}
	if typ != nil && !oneOf(*typ, types) {
		r.wrong(name+"Type", rule)
		return term{}
	}
	if typ == nil || value == nil {
		r.wrong(name+"Value", rule)
		return term{}
	}
	n, ok := cents(*value)
	if !ok {
		r.wrong(name+"Value", rule)
		return term{}
	}
	return term{*typ, n}
}

// closing is the end of a charge: the receiving key, then the message when it is given (pixCharge.R3, R9).
func (r *reader) closing(key string, message *string) string {
	if message == nil {
		return `,"chave":` + key + `}`
	}
	return `,"chave":` + key + `,"solicitacaoPagador":` + r.text("message", "pixCharge.R9", 140, *message) + `}`
}

// discountDate reads the last day of a discount: a real day, not after the due day, for a fixed discount, and none for
// the others (pixCharge.R15).
func (r *reader) discountDate(d term, due int64, s *string) {
	if !d.fixed() {
		if s != nil {
			r.wrong("discountDate", "pixCharge.R15")
		}
		return
	}
	if last, ok := dayOf(s); !ok || last > due {
		r.wrong("discountDate", "pixCharge.R15")
	}
}

// term is the type and the value, in hundredths, of a fine, an interest, a rebate or a discount. The type is "" when
// none is given.
type term struct {
	typ   string
	value int64
}

// below reports whether a rebate or a discount stays below its bound: the amount when its type is one of amounts, else
// 100 percent (pixCharge.R14, R15). A term that is not given is below any bound.
func (t term) below(amount int64, amounts string) bool {
	if t.typ == "" {
		return true
	}
	bound := int64(hundred)
	if strings.Contains(amounts, t.typ) {
		bound = amount
	}
	return t.value < bound
}

// member is the member of "valor" for the term, named name, or "" when none is given.
func (t term) member(name string) string {
	if t.typ == "" {
		return ""
	}
	return fmt.Sprintf(`,%q:{"modalidade":%s,"valorPerc":%s}`, name, t.typ, money(t.value))
}

// fixed reports whether the term is a discount until its last day, of type 1 or 2 (pixCharge.R15).
func (t term) fixed() bool {
	return t.typ == "1" || t.typ == "2"
}

// discountMember is the member "desconto" of "valor", or "" when no discount is given. A fixed discount names its last
// day (pixCharge.R15).
func (t term) discountMember(until *string) string {
	if t.typ == "" {
		return ""
	}
	how := `"valorPerc":` + money(t.value)
	if t.fixed() {
		how = fmt.Sprintf(`"descontoDataFixa":[{"data":%q,%s}]`, *until, how)
	}
	return fmt.Sprintf(`,"desconto":{"modalidade":%s,%s}`, t.typ, how)
}

// quote is text as a JSON string. Only " and \ take a backslash (pixCharge.R3).
func quote(s string) string {
	return `"` + escaper.Replace(s) + `"`
}

// oneOf reports whether v is one character, and that character is in set (pixCharge.R12 to R15).
func oneOf(v, set string) bool {
	return len(v) == 1 && strings.Contains(set, v)
}

// cents is an amount in hundredths: no sign, no leading zero, one or two places, above zero (pixCharge.R5). False
// when v is not one.
func cents(v string) (int64, bool) {
	m := moneyShape.FindStringSubmatch(v)
	if m == nil {
		return 0, false
	}
	// The places, padded with zeros to two.
	n, _ := strconv.ParseInt(m[1]+(m[2] + "00")[:2], 10, 64)
	return n, n > 0
}

// money is an amount in hundredths as a JSON string with two places.
func money(n int64) string {
	return fmt.Sprintf(`"%d.%02d"`, n/100, n%100)
}

// dayOf is the day of s, when s is given and is a real day.
func dayOf(s *string) (int64, bool) {
	if s == nil {
		return 0, false
	}
	return calendar.Parse(*s)
}
