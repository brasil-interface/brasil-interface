// Package pixautomatic checks the recurrence ids of Pix Automático, builds the JSON bodies of its recurrences,
// confirmations and charges, and reads what the PSP sends about them (pixAutomatic.R1 to R16). It sends nothing.
package pixautomatic

import (
	"fmt"
	"regexp"
	"strconv"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/pixbody"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/pixfields"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixcharge"
)

// RecurrenceIdInfo is what a recurrence id says.
type RecurrenceIdInfo struct {
	// AllowsRetry is whether a charge can be tried again after its due date.
	AllowsRetry bool `json:"allowsRetry"`
	// Ispb is the ISPB of the institution that created it.
	Ispb string `json:"ispb"`
	// CreatedOn is the day it was created, YYYY-MM-DD.
	CreatedOn string `json:"createdOn"`
}

// RecurrenceInput holds the fields of a recurrence. Optional fields are nil when not given.
type RecurrenceInput struct {
	// Contract is the number of the contract, up to 35 characters (pixAutomatic.R4).
	Contract string
	// PayerTaxId is the CPF or CNPJ of the payer, masked or not (pixAutomatic.R4).
	PayerTaxId string
	// PayerName is the name of the payer, up to 140 characters (pixAutomatic.R4).
	PayerName string
	// StartDate is the first day, YYYY-MM-DD (pixAutomatic.R6).
	StartDate string
	// Frequency is SEMANAL, MENSAL, TRIMESTRAL, SEMESTRAL or the yearly one (pixAutomatic.R5).
	Frequency string
	// RetryPolicy is NAO_PERMITE or PERMITE_3R_7D (pixAutomatic.R5).
	RetryPolicy string
	// EndDate is the last day (pixAutomatic.R6). Without it, there is no end.
	EndDate *string
	// Description is what is charged, up to 35 characters (pixAutomatic.R4).
	Description *string
	// Amount is the fixed amount in reais (pixAutomatic.R7).
	Amount *string
	// MinimumAmount is, when the amount varies, the lowest maximum the payer can set (pixAutomatic.R7).
	MinimumAmount *string
	// Location is the number of the location, to show a QR code (pixAutomatic.R8).
	Location *string
	// Txid is the txid of the charge that is paid when the payer authorises (pixAutomatic.R8).
	Txid *string
}

// ConfirmationInput holds the fields of a request to confirm a recurrence. Branch is nil when not given.
type ConfirmationInput struct {
	// RecurrenceId is the recurrence id (pixAutomatic.R9).
	RecurrenceId string
	// ExpiresAt is when the request expires, such as 2026-01-31T23:59:59-03:00 (pixAutomatic.R10).
	ExpiresAt string
	// PayerTaxId is the CPF or CNPJ of the payer, masked or not (pixAutomatic.R11).
	PayerTaxId string
	// Ispb is the ISPB of the PSP of the payer (pixAutomatic.R11).
	Ispb string
	// Account is the account of the payer (pixAutomatic.R11).
	Account string
	// Branch is the branch of the payer (pixAutomatic.R11).
	Branch *string
}

// RecurringChargeInput holds the fields of a charge of a recurrence. Optional fields are nil when not given.
type RecurringChargeInput struct {
	// RecurrenceId is the recurrence id (pixAutomatic.R9).
	RecurrenceId string
	// Amount is the amount in reais (pixAutomatic.R7).
	Amount string
	// DueDate is the due date, YYYY-MM-DD (pixAutomatic.R6).
	DueDate string
	// Account is the account that receives (pixAutomatic.R11).
	Account string
	// AccountType is CORRENTE, POUPANCA or PAGAMENTO (pixAutomatic.R12).
	AccountType string
	// Branch is the branch that receives (pixAutomatic.R11).
	Branch *string
	// AdjustToBusinessDay is true or false: whether a due date that is not a business day moves to the next one.
	// Without it, true (pixAutomatic.R13).
	AdjustToBusinessDay *string
	// Message is the text shown to the payer, up to 140 characters (pixAutomatic.R4).
	Message *string
}

var (
	idShape   = regexp.MustCompile(`^R([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}$`)
	timeShape = regexp.MustCompile(`^([0-9]{4}-[0-9]{2}-[0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]` +
		`(?:\.[0-9]+)?(?:Z|[+-](?:[01][0-9]|2[0-3]):[0-5][0-9])$`)
	ispbShape     = regexp.MustCompile(`^[0-9A-Z]{8}$`)
	locationShape = regexp.MustCompile(`^\d{1,16}$`)
)

// maxSafeInteger is the largest whole number a JSON reader holds exactly, 2^53 - 1 (pixAutomatic.R8).
const maxSafeInteger = 9007199254740991

// reader reads the fields of a request in their order. Its checks are those of the shared reader, and these.
type reader struct {
	*pixfields.Reader
}

// isDay reports whether s is an ISO date of a day that exists.
func isDay(s string) bool {
	_, ok := calendar.Parse(s)
	return ok
}

// day is v as a day that exists, YYYY-MM-DD (pixAutomatic.R6).
func (r reader) day(field, v string) string {
	if r.Valid(field, v) && !isDay(v) {
		r.Wrong(field, "pixAutomatic.R6")
	}
	return v
}

// end is the member "dataFinal" of a recurrence, with its comma, or "" when there is no end. The end is not before the
// start (pixAutomatic.R6).
func (r reader) end(start string, v *string) string {
	if v == nil {
		return ""
	}
	if r.day("endDate", *v) < start {
		r.Wrong("endDate", "pixAutomatic.R6")
	}
	return `"dataFinal":"` + *v + `",`
}

// description is the member "objeto" of a recurrence, with its comma, or "" when there is none (pixAutomatic.R4).
func (r reader) description(v *string) string {
	if v == nil {
		return ""
	}
	return `,"objeto":` + r.Text("description", "pixAutomatic.R4", 35, *v)
}

// location is the member "loc" of a recurrence, with its comma, or "" when there is none (pixAutomatic.R8).
func (r reader) location(v *string) string {
	if v == nil || !r.Valid("location", *v) {
		return ""
	}
	n, _ := strconv.ParseInt(*v, 10, 64)
	if !locationShape.MatchString(*v) || n > maxSafeInteger {
		r.Wrong("location", "pixAutomatic.R8")
	}
	return `,"loc":` + strconv.FormatInt(n, 10)
}

// journey is the member "ativacao" of a recurrence, with its comma, or "" when there is no txid. The txid is not
// trimmed (pixAutomatic.R8).
func (r reader) journey(v *string) string {
	if v == nil {
		return ""
	}
	if r.Valid("txid", *v) && (!pixcharge.IsValidTxid(*v) || norm.Trim(*v) != *v) {
		r.Wrong("txid", "pixAutomatic.R8")
	}
	return `,"ativacao":{"dadosJornada":{"txid":"` + *v + `"}}`
}

// id is the recurrence id v, trimmed, as the member "idRec" (pixAutomatic.R9).
func (r reader) id(v string) string {
	id := norm.Trim(v)
	if r.Valid("recurrenceId", v) && !IsValidRecurrenceId(id) {
		r.Wrong("recurrenceId", "pixAutomatic.R9")
	}
	return `"idRec":"` + id + `"`
}

// account is the account v, 1 to 20 characters, as the member "conta" (pixAutomatic.R11).
func (r reader) account(v string) string {
	return `"conta":` + r.Text("account", "pixAutomatic.R11", 20, v)
}

// expires is the time v a request expires, RFC 3339 with upper case T and Z, on a day that exists (pixAutomatic.R10).
func (r reader) expires(v string) string {
	if !r.Valid("expiresAt", v) {
		return v
	}
	if m := timeShape.FindStringSubmatch(v); len(m) == 0 || !isDay(m[1]) {
		r.Wrong("expiresAt", "pixAutomatic.R10")
	}
	return v
}

// value is the valor object of a recurrence, with its comma, or "" when there is no amount. The fixed amount comes
// first; when the amount varies, the lowest maximum comes instead (pixAutomatic.R7).
func (r reader) value(amount, minimum *string) string {
	var fixed, floor int64
	if amount != nil {
		fixed = r.Positive("amount", "pixAutomatic.R7", *amount)
	}
	if minimum != nil {
		floor = r.Positive("minimumAmount", "pixAutomatic.R7", *minimum)
		if amount != nil {
			r.Wrong("minimumAmount", "pixAutomatic.R7")
		}
		return `,"valor":{"valorMinimoRecebedor":` + pixfields.Money(floor) + `}`
	}
	if amount != nil {
		return `,"valor":{"valorRec":` + pixfields.Money(fixed) + `}`
	}
	return ""
}

// nilFields is the error of a call without fields, which is not an object (pixAutomatic.R3).
func nilFields(fn string) error {
	return norm.Fail(brasilinterface.KindInvalidArgument, fn, "fields", "pixAutomatic.R3", "bad fields")
}

// IsValidRecurrenceId reports whether value is a well-formed recurrence id, idRec: R, R or N for a retry, the ISPB, the
// day it was created and 11 letters or digits (pixAutomatic.R1). Spaces at the ends are trimmed (C-NORM-2). It never
// fails for the value.
func IsValidRecurrenceId(value string) bool {
	v, ok := norm.Bounded(value)
	if !ok {
		return false
	}
	m := idShape.FindStringSubmatch(v)
	return len(m) > 0 && isDay(m[3]+"-"+m[4]+"-"+m[5])
}

// GetRecurrenceInfo is what a recurrence id says: whether it allows a retry, the ISPB and the day it was created
// (pixAutomatic.R2). The error is invalid_input for an id that IsValidRecurrenceId refuses.
func GetRecurrenceInfo(value string) (RecurrenceIdInfo, error) {
	if !IsValidRecurrenceId(value) {
		return RecurrenceIdInfo{}, norm.Fail(
			brasilinterface.KindInvalidInput, "pixAutomatic.getRecurrenceInfo", "", "pixAutomatic.R1",
			"not a recurrence id",
		)
	}
	id := norm.Trim(value)
	return RecurrenceIdInfo{
		AllowsRetry: id[1] == 'R',
		Ispb:        id[2:10],
		CreatedOn:   id[10:14] + "-" + id[14:16] + "-" + id[16:18],
	}, nil
}

// BuildRecurrence is the JSON body that creates a recurrence, for POST /rec of the Pix API (pixAutomatic.R3). It sends
// nothing. The error is invalid_argument for the first field, in the order of RecurrenceInput, that is wrong.
func BuildRecurrence(in *RecurrenceInput) (string, error) {
	const fn = "pixAutomatic.buildRecurrence"
	if in == nil {
		return "", nilFields(fn)
	}
	read := reader{pixfields.New(fn, "pixAutomatic.R3", "")}
	contract := read.Text("contract", "pixAutomatic.R4", 35, in.Contract)
	document := read.Document(in.PayerTaxId, "pixAutomatic.R4")
	name := read.Text("payerName", "pixAutomatic.R4", 140, in.PayerName)
	start := read.day("startDate", in.StartDate)
	frequency := read.Choice("frequency", "pixAutomatic.R5",
		[]string{"SEMANAL", "MENSAL", "TRIMESTRAL", "SEMESTRAL", "ANUAL"}, in.Frequency)
	policy := read.Choice("retryPolicy", "pixAutomatic.R5", []string{"NAO_PERMITE", "PERMITE_3R_7D"}, in.RetryPolicy)
	end := read.end(start, in.EndDate)
	about := read.description(in.Description)
	value := read.value(in.Amount, in.MinimumAmount)
	loc := read.location(in.Location)
	journey := read.journey(in.Txid)
	if err := read.Err(); err != nil {
		return "", err
	}
	link := fmt.Sprintf(`"vinculo":{"contrato":%s,"devedor":{%s,"nome":%s}%s}`, contract, document, name, about)
	schedule := fmt.Sprintf(`"calendario":{"dataInicial":%q,%s"periodicidade":%q}`, start, end, frequency)
	return fmt.Sprintf(`{%s,%s%s,"politicaRetentativa":%q%s%s}`, link, schedule, value, policy, loc, journey), nil
}

// BuildConfirmation is the JSON body that asks the payer to confirm a recurrence, for POST /solicrec of the Pix API
// (pixAutomatic.R3). It sends nothing. The errors are those of BuildRecurrence.
func BuildConfirmation(in *ConfirmationInput) (string, error) {
	const fn = "pixAutomatic.buildConfirmation"
	if in == nil {
		return "", nilFields(fn)
	}
	read := reader{pixfields.New(fn, "pixAutomatic.R3", "")}
	id := read.id(in.RecurrenceId)
	expires := read.expires(in.ExpiresAt)
	document := read.Document(in.PayerTaxId, "pixAutomatic.R11")
	if read.Valid("ispb", in.Ispb) && !ispbShape.MatchString(in.Ispb) {
		read.Wrong("ispb", "pixAutomatic.R11")
	}
	account := read.account(in.Account)
	branch := read.Member("agencia", "branch", "pixAutomatic.R11", 4, in.Branch)
	if err := read.Err(); err != nil {
		return "", err
	}
	return fmt.Sprintf(`{%s,"calendario":{"dataExpiracaoSolicitacao":%q},`+
		`"destinatario":{%s%s,%s,"ispbParticipante":%q}}`, id, expires, branch, account, document, in.Ispb), nil
}

// BuildCharge is the JSON body of a charge of a recurrence, for PUT /cobr/{txid} or POST /cobr of the Pix API
// (pixAutomatic.R3). It sends nothing. The errors are those of BuildRecurrence.
func BuildCharge(in *RecurringChargeInput) (string, error) {
	const fn = "pixAutomatic.buildCharge"
	if in == nil {
		return "", nilFields(fn)
	}
	read := reader{pixfields.New(fn, "pixAutomatic.R3", "")}
	id := read.id(in.RecurrenceId)
	amount := pixfields.Money(read.Positive("amount", "pixAutomatic.R7", in.Amount))
	dueDate := read.day("dueDate", in.DueDate)
	account := read.account(in.Account)
	accountType := read.Choice("accountType", "pixAutomatic.R12",
		[]string{"CORRENTE", "POUPANCA", "PAGAMENTO"}, in.AccountType)
	branch := read.Member("agencia", "branch", "pixAutomatic.R11", 4, in.Branch)
	flag := "true"
	if in.AdjustToBusinessDay != nil {
		flag = *in.AdjustToBusinessDay
	}
	adjust := read.Choice("adjustToBusinessDay", "pixAutomatic.R13", []string{"true", "false"}, flag)
	message := read.Member("infoAdicional", "message", "pixAutomatic.R4", 140, in.Message)
	if err := read.Err(); err != nil {
		return "", err
	}
	return fmt.Sprintf(`{%s,%s"calendario":{"dataDeVencimento":%q},"valor":{"original":%s},`+
		`"ajusteDiaUtil":%s,"recebedor":{%s%s,"tipoConta":%q}}`,
		id, message, dueDate, amount, adjust, branch, account, accountType), nil
}

// GetRecurrences is the recurrences of a notification, in order (pixAutomatic.R15). The error is invalid_input for a
// body that is not the JSON of a recurrence notification.
func GetRecurrences(body string) ([]RecurrenceNotice, error) {
	read := pixbody.New("pixAutomatic.getRecurrences", "pixAutomatic.R14")
	items, found := read.List(read.Parse(body), "recs", "pixAutomatic.R15")
	if !found {
		read.Bad("recs", "pixAutomatic.R15")
	}
	out := make([]RecurrenceNotice, 0, len(items))
	for _, item := range items {
		out = append(out, notice(read, item))
	}
	if err := read.Err(); err != nil {
		return nil, err
	}
	return out, nil
}

// GetCharges is the recurring charges of a notification, in order (pixAutomatic.R16). The errors are those of
// GetRecurrences.
func GetCharges(body string) ([]RecurringChargeNotice, error) {
	read := pixbody.New("pixAutomatic.getCharges", "pixAutomatic.R14")
	items, found := read.List(read.Parse(body), "cobsr", "pixAutomatic.R16")
	if !found {
		read.Bad("cobsr", "pixAutomatic.R16")
	}
	out := make([]RecurringChargeNotice, 0, len(items))
	for _, item := range items {
		n := notice(read, item)
		out = append(out, RecurringChargeNotice{
			RecurrenceNotice: n,
			Txid:             read.Text(item, "txid"),
			Amount:           read.OptionalAmount(read.Child(item, "valor"), "original"),
		})
	}
	if err := read.Err(); err != nil {
		return nil, err
	}
	return out, nil
}
