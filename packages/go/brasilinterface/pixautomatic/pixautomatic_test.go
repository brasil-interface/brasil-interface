package pixautomatic_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixautomatic"
)

const (
	fnRecurrence     = "pixAutomatic.buildRecurrence"
	fnConfirmation   = "pixAutomatic.buildConfirmation"
	fnCharge         = "pixAutomatic.buildCharge"
	fnRecurrenceInfo = "pixAutomatic.getRecurrenceInfo"
	fnGetRecurrences = "pixAutomatic.getRecurrences"
	fnGetCharges     = "pixAutomatic.getCharges"
	ruleR1           = "pixAutomatic.R1"
	ruleR3           = "pixAutomatic.R3"
	ruleR4           = "pixAutomatic.R4"
	ruleR5           = "pixAutomatic.R5"
	ruleR6           = "pixAutomatic.R6"
	ruleR7           = "pixAutomatic.R7"
	ruleR8           = "pixAutomatic.R8"
	ruleR9           = "pixAutomatic.R9"
	ruleR10          = "pixAutomatic.R10"
	ruleR11          = "pixAutomatic.R11"
	ruleR12          = "pixAutomatic.R12"
	ruleR13          = "pixAutomatic.R13"
	ruleR14          = "pixAutomatic.R14"
	ruleR15          = "pixAutomatic.R15"
	ruleR16          = "pixAutomatic.R16"
	fieldContract    = "contract"
	fieldPayerTaxID  = "payerTaxId"
	fieldPayerName   = "payerName"
	fieldStartDate   = "startDate"
	fieldEndDate     = "endDate"
	fieldDescription = "description"
	fieldAmount      = "amount"
	fieldMinimum     = "minimumAmount"
	fieldLocation    = "location"
	fieldTxid        = "txid"
	fieldRecID       = "recurrenceId"
	fieldExpires     = "expiresAt"
	fieldBranch      = "branch"
	fieldAccount     = "account"
	fieldMessage     = "message"
	fieldAdjust      = "adjustToBusinessDay"
	fieldFields      = "fields"
	// recurrenceID is a recurrence id that allows a retry, created on 2024-01-15 by the ISPB 12345678.
	recurrenceID = "RR1234567820240115abcdefghijk"
	// monthly is the frequency of the recurrences of the tests.
	monthly = "MENSAL"
)

// ptr is a pointer to s, for an optional field.
func ptr(s string) *string {
	return &s
}

// wantError checks that err is a library error of kind, raised by fn on field with rule (C-ERR-3). It never compares
// messages.
func wantError(t *testing.T, err error, kind brasilinterface.Kind, fn, field, rule string) {
	t.Helper()
	var e *brasilinterface.Error
	if !errors.As(err, &e) {
		t.Fatalf("err = %v, want a library error", err)
	}
	if e.Kind != kind || e.Function != fn || e.Field != field || e.Rule != rule {
		t.Fatalf("error = {%s %s %q %s}, want {%s %s %q %s}", e.Kind, e.Function, e.Field, e.Rule,
			kind, fn, field, rule)
	}
}

// child is the JSON object at key in node, which must be one.
func child(t *testing.T, node map[string]any, key string) map[string]any {
	t.Helper()
	obj, ok := node[key].(map[string]any)
	if !ok {
		t.Fatalf("%s is not an object in %v", key, node)
	}
	return obj
}

// decodeObject is the JSON object of body, for a body that must be one.
func decodeObject(t *testing.T, body string) map[string]any {
	t.Helper()
	var got map[string]any
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatalf("body is not JSON: %v\n%s", err, body)
	}
	return got
}

// recurrence is a recurrence that is valid, to change one field of.
func recurrence() pixautomatic.RecurrenceInput {
	return pixautomatic.RecurrenceInput{
		Contract:    "63100862",
		PayerTaxId:  "12345678909",
		PayerName:   "Fulano de Tal",
		StartDate:   "2024-04-01",
		Frequency:   monthly,
		RetryPolicy: "NAO_PERMITE",
	}
}

// confirmation is a request to confirm that is valid, to change one field of.
func confirmation() pixautomatic.ConfirmationInput {
	return pixautomatic.ConfirmationInput{
		RecurrenceId: recurrenceID,
		ExpiresAt:    "2023-12-20T12:17:11.926Z",
		PayerTaxId:   "12345678909",
		Ispb:         "91193552",
		Account:      "550689",
	}
}

// charge is a charge of a recurrence that is valid, to change one field of.
func charge() pixautomatic.RecurringChargeInput {
	return pixautomatic.RecurringChargeInput{
		RecurrenceId: recurrenceID,
		Amount:       "106.07",
		DueDate:      "2024-04-15",
		Account:      "012682",
		AccountType:  "CORRENTE",
	}
}

func TestARecurrenceIdIsValidOnlyWhenWellFormed(t *testing.T) {
	t.Parallel()
	cases := map[string]bool{
		recurrenceID:                     true,
		" " + recurrenceID + " ":         true,
		"RN1234567820240115abcdefghijk":  true,
		"RX1234567820240115abcdefghijk":  false,
		"RR1234567820240230abcdefghijk":  false,
		"RR123456782024011abcdefghijk":   false,
		"RR1234567x20240115abcdefghijk":  false,
		"RR12345678202401150abcdefghijk": false,
		"RR1234567820240115abcdefghijkl": false,
		"RR1234567820240115abcdefghij!":  false,
		"":                               false,
	}
	for id, want := range cases {
		if got := pixautomatic.IsValidRecurrenceId(id); got != want {
			t.Errorf("IsValidRecurrenceId(%q) = %v, want %v", id, got, want)
		}
	}
}

func TestTheInfoOfARecurrenceIdIsReadFromItsPlaces(t *testing.T) {
	t.Parallel()
	info, err := pixautomatic.GetRecurrenceInfo(" " + recurrenceID + " ")
	if err != nil {
		t.Fatal(err)
	}
	want := pixautomatic.RecurrenceIdInfo{AllowsRetry: true, Ispb: "12345678", CreatedOn: "2024-01-15"}
	if info != want {
		t.Fatalf("info = %+v, want %+v", info, want)
	}
	info, err = pixautomatic.GetRecurrenceInfo("RN1234567820240115abcdefghijk")
	if err != nil || info.AllowsRetry {
		t.Fatalf("info = %+v, %v, want no retry", info, err)
	}
	_, err = pixautomatic.GetRecurrenceInfo("not an id")
	wantError(t, err, brasilinterface.KindInvalidInput, fnRecurrenceInfo, "", ruleR1)
}

func TestARecurrenceIsJSONThatReadsBack(t *testing.T) {
	t.Parallel()
	in := recurrence()
	in.PayerTaxId = "123.456.789-09"
	in.MinimumAmount = ptr("50")
	body, err := pixautomatic.BuildRecurrence(&in)
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]any{
		"vinculo": map[string]any{
			"contrato": "63100862",
			"devedor":  map[string]any{"cpf": "12345678909", "nome": "Fulano de Tal"},
		},
		"calendario":          map[string]any{"dataInicial": "2024-04-01", "periodicidade": monthly},
		"valor":               map[string]any{"valorMinimoRecebedor": "50.00"},
		"politicaRetentativa": "NAO_PERMITE",
	}
	if got := decodeObject(t, body); !reflect.DeepEqual(got, want) {
		t.Fatalf("body = %s, want %v", body, want)
	}
}

func TestAFullRecurrenceKeepsEveryOptionalMember(t *testing.T) {
	t.Parallel()
	in := recurrence()
	in.PayerTaxId = "11222333000181"
	in.PayerName = "Beltrano da Silva"
	in.EndDate = ptr("2025-04-01")
	in.Description = ptr("Serviço de Streamming de Música.")
	in.Amount = ptr("35")
	in.Location = ptr("0108")
	in.Txid = ptr("33beb661beda44a8928fef47dbeb2dc5")
	body, err := pixautomatic.BuildRecurrence(&in)
	if err != nil {
		t.Fatal(err)
	}
	got := decodeObject(t, body)
	if got["loc"] != float64(108) || child(t, got, "valor")["valorRec"] != "35.00" {
		t.Fatalf("body = %s", body)
	}
	if child(t, child(t, got, "ativacao"), "dadosJornada")["txid"] != *in.Txid {
		t.Fatalf("body = %s, want the txid", body)
	}
	if child(t, got, "calendario")["dataFinal"] != "2025-04-01" ||
		child(t, got, "vinculo")["objeto"] != "Serviço de Streamming de Música." {
		t.Fatalf("body = %s, want the end and the object", body)
	}
}

// recurrenceCase is a case of Recurrences with the field and the rule that name the wrong field.
type recurrenceCase struct {
	name   string
	change func(*pixautomatic.RecurrenceInput)
	field  string
	rule   string
}

// badRecurrences are recurrences with one wrong field, each with the field and rule that name it.
func badRecurrences() []recurrenceCase {
	long := strings.Repeat("a", 36)
	return []recurrenceCase{
		{"an empty contract", func(in *pixautomatic.RecurrenceInput) { in.Contract = "" }, fieldContract, ruleR4},
		{"a bad CPF", func(in *pixautomatic.RecurrenceInput) { in.PayerTaxId = "123" }, fieldPayerTaxID, ruleR4},
		{
			"a name with a line break", func(in *pixautomatic.RecurrenceInput) { in.PayerName = "a\nb" },
			fieldPayerName, ruleR4,
		},
		{
			"a day that does not exist", func(in *pixautomatic.RecurrenceInput) { in.StartDate = "2024-02-30" },
			fieldStartDate, ruleR6,
		},
		{
			"a frequency that is not one", func(in *pixautomatic.RecurrenceInput) { in.Frequency = "DIARIO" },
			"frequency", ruleR5,
		},
		{
			"a retry policy that is not one", func(in *pixautomatic.RecurrenceInput) { in.RetryPolicy = "SEMPRE" },
			"retryPolicy", ruleR5,
		},
		{
			"an end before the start", func(in *pixautomatic.RecurrenceInput) { in.EndDate = ptr("2024-03-31") },
			fieldEndDate, ruleR6,
		},
		{
			"a description of 36 characters", func(in *pixautomatic.RecurrenceInput) { in.Description = &long },
			fieldDescription, ruleR4,
		},
		{"a zero amount", func(in *pixautomatic.RecurrenceInput) { in.Amount = ptr("0") }, fieldAmount, ruleR7},
		{"a fixed amount and a minimum", func(in *pixautomatic.RecurrenceInput) {
			in.Amount = ptr("10")
			in.MinimumAmount = ptr("5")
		}, fieldMinimum, ruleR7},
		{
			"a location with a letter", func(in *pixautomatic.RecurrenceInput) { in.Location = ptr("10a") },
			fieldLocation, ruleR8,
		},
		{
			"a location above 2^53 - 1",
			func(in *pixautomatic.RecurrenceInput) { in.Location = ptr("9007199254740992") },
			fieldLocation, ruleR8,
		},
		{
			"a txid that is not one", func(in *pixautomatic.RecurrenceInput) { in.Txid = ptr("curto") }, fieldTxid,
			ruleR8,
		},
		{"a txid with a space", func(in *pixautomatic.RecurrenceInput) {
			in.Txid = ptr(" 33beb661beda44a8928fef47dbeb2dc5")
		}, fieldTxid, ruleR8},
	}
}

// notTextRecurrences are recurrences with a field that is not UTF-8, which is not text (pixAutomatic.R3).
func notTextRecurrences() []recurrenceCase {
	return []recurrenceCase{
		{
			"a name that is not UTF-8", func(in *pixautomatic.RecurrenceInput) { in.PayerName = "\xff" },
			fieldPayerName, ruleR3,
		},
		{
			"a frequency that is not UTF-8", func(in *pixautomatic.RecurrenceInput) { in.Frequency = "\xff" },
			"frequency", ruleR3,
		},
		{
			"a payer tax id that is not UTF-8", func(in *pixautomatic.RecurrenceInput) { in.PayerTaxId = "\xff" },
			fieldPayerTaxID, ruleR3,
		},
	}
}

func TestAWrongRecurrenceNamesTheFieldAndTheRule(t *testing.T) {
	t.Parallel()
	for _, c := range append(badRecurrences(), notTextRecurrences()...) {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			in := recurrence()
			c.change(&in)
			_, err := pixautomatic.BuildRecurrence(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnRecurrence, c.field, c.rule)
		})
	}
}

func TestAMissingFieldsIsInvalidArgument(t *testing.T) {
	t.Parallel()
	_, err := pixautomatic.BuildRecurrence(nil)
	wantError(t, err, brasilinterface.KindInvalidArgument, fnRecurrence, fieldFields, ruleR3)
	_, err = pixautomatic.BuildConfirmation(nil)
	wantError(t, err, brasilinterface.KindInvalidArgument, fnConfirmation, fieldFields, ruleR3)
	_, err = pixautomatic.BuildCharge(nil)
	wantError(t, err, brasilinterface.KindInvalidArgument, fnCharge, fieldFields, ruleR3)
}

func TestAConfirmationIsJSONWithTheIdAndThePayer(t *testing.T) {
	t.Parallel()
	in := confirmation()
	in.RecurrenceId = " " + recurrenceID + " "
	in.Branch = ptr("2569")
	in.PayerTaxId = "11.222.333/0001-81"
	body, err := pixautomatic.BuildConfirmation(&in)
	if err != nil {
		t.Fatal(err)
	}
	got := decodeObject(t, body)
	if got["idRec"] != recurrenceID {
		t.Fatalf("body = %s, want the trimmed id", body)
	}
	payer := child(t, got, "destinatario")
	if payer["agencia"] != "2569" || payer["cnpj"] != "11222333000181" ||
		payer["ispbParticipante"] != "91193552" {
		t.Fatalf("destinatario = %v", payer)
	}
}

// confirmationCase is a case of Confirmations with the field and the rule that name the wrong field.
type confirmationCase struct {
	name   string
	change func(*pixautomatic.ConfirmationInput)
	field  string
	rule   string
}

// badConfirmations are requests to confirm with one wrong field, each with the field and rule that name it.
func badConfirmations() []confirmationCase {
	return []confirmationCase{
		{"a bad id", func(in *pixautomatic.ConfirmationInput) { in.RecurrenceId = "RX" }, fieldRecID, ruleR9},
		{
			"an expiry that is not UTF-8", func(in *pixautomatic.ConfirmationInput) { in.ExpiresAt = "\xff" },
			fieldExpires, ruleR3,
		},
		{
			"an expiry without T", func(in *pixautomatic.ConfirmationInput) { in.ExpiresAt = "2023-12-20 12:17:11Z" },
			fieldExpires, ruleR10,
		},
		{"an expiry of a day that does not exist", func(in *pixautomatic.ConfirmationInput) {
			in.ExpiresAt = "2023-02-29T12:00:00Z"
		}, fieldExpires, ruleR10},
		{"a bad payer", func(in *pixautomatic.ConfirmationInput) { in.PayerTaxId = "1" }, fieldPayerTaxID, ruleR11},
		{"a lower case ISPB", func(in *pixautomatic.ConfirmationInput) { in.Ispb = "9119355a" }, "ispb", ruleR11},
		{"an empty account", func(in *pixautomatic.ConfirmationInput) { in.Account = "" }, fieldAccount, ruleR11},
		{
			"a branch of 5 characters", func(in *pixautomatic.ConfirmationInput) { in.Branch = ptr("25690") },
			fieldBranch, ruleR11,
		},
	}
}

func TestAWrongConfirmationNamesTheFieldAndTheRule(t *testing.T) {
	t.Parallel()
	for _, c := range badConfirmations() {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			in := confirmation()
			c.change(&in)
			_, err := pixautomatic.BuildConfirmation(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnConfirmation, c.field, c.rule)
		})
	}
}

func TestAChargeOfARecurrenceIsJSONWithItsDefaults(t *testing.T) {
	t.Parallel()
	in := charge()
	in.RecurrenceId = " " + recurrenceID + " "
	in.Message = ptr("Serviços de Streamming de Música e Filmes.")
	in.Branch = ptr("9708")
	body, err := pixautomatic.BuildCharge(&in)
	if err != nil {
		t.Fatal(err)
	}
	got := decodeObject(t, body)
	adjust, isBool := got["ajusteDiaUtil"].(bool)
	if got["idRec"] != recurrenceID || !isBool || !adjust || got["infoAdicional"] == nil {
		t.Fatalf("body = %s", body)
	}
	receiver := child(t, got, "recebedor")
	if receiver["agencia"] != "9708" || receiver["tipoConta"] != "CORRENTE" {
		t.Fatalf("recebedor = %v", receiver)
	}
	in.AdjustToBusinessDay = ptr("false")
	body, err = pixautomatic.BuildCharge(&in)
	if err != nil || !strings.Contains(body, `"ajusteDiaUtil":false`) {
		t.Fatalf("body = %s, %v, want no adjustment", body, err)
	}
}

// chargeCase is a case of Charges with the field and the rule that name the wrong field.
type chargeCase struct {
	name   string
	change func(*pixautomatic.RecurringChargeInput)
	field  string
	rule   string
}

// badCharges are charges with one wrong field, each with the field and rule that name it.
func badCharges() []chargeCase {
	return []chargeCase{
		{"a bad id", func(in *pixautomatic.RecurringChargeInput) { in.RecurrenceId = "x" }, fieldRecID, ruleR9},
		{"a zero amount", func(in *pixautomatic.RecurringChargeInput) { in.Amount = "0.00" }, fieldAmount, ruleR7},
		{
			"a due date that does not exist", func(in *pixautomatic.RecurringChargeInput) { in.DueDate = "2024-13-01" },
			"dueDate", ruleR6,
		},
		{"an empty account", func(in *pixautomatic.RecurringChargeInput) { in.Account = "" }, fieldAccount, ruleR11},
		{
			"an account type that is not one", func(in *pixautomatic.RecurringChargeInput) { in.AccountType = "X" },
			"accountType", ruleR12,
		},
		{"an empty branch", func(in *pixautomatic.RecurringChargeInput) { in.Branch = ptr("") }, fieldBranch, ruleR11},
		{"an adjustment that is not a boolean", func(in *pixautomatic.RecurringChargeInput) {
			in.AdjustToBusinessDay = ptr("sim")
		}, fieldAdjust, ruleR13},
		{"a message with a control character", func(in *pixautomatic.RecurringChargeInput) {
			in.Message = ptr("\t")
		}, fieldMessage, ruleR4},
	}
}

func TestAWrongChargeNamesTheFieldAndTheRule(t *testing.T) {
	t.Parallel()
	for _, c := range badCharges() {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			in := charge()
			c.change(&in)
			_, err := pixautomatic.BuildCharge(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnCharge, c.field, c.rule)
		})
	}
}

func TestARejectionSaysWhy(t *testing.T) {
	t.Parallel()
	encerramento := `{"rejeicao":{"codigo":"AP13","descricao":"Rejeitada pelo pagador"}}`
	body := `{"recs":[{"idRec":"` + recurrenceID + `","status":"REJEITADA","encerramento":` + encerramento + `}]}`
	got, err := pixautomatic.GetRecurrences(body)
	if err != nil {
		t.Fatal(err)
	}
	if got[0].RecurrenceId != recurrenceID || got[0].Status != "REJEITADA" ||
		*got[0].ReasonCode != "AP13" || *got[0].Reason != "Rejeitada pelo pagador" {
		t.Fatalf("notice = %+v", got[0])
	}
}

func TestAnEmptyRejectionGivesWayToTheCancellation(t *testing.T) {
	t.Parallel()
	cancelled := `{"idRec":"` + recurrenceID + `","status":"CANCELADA","encerramento":{"rejeicao":{},` +
		`"cancelamento":{"codigo":"AP99","descricao":"Cancelada"}}}`
	got, err := pixautomatic.GetRecurrences(`{"recs":[` + cancelled + `]}`)
	if err != nil || *got[0].ReasonCode != "AP99" || *got[0].Reason != "Cancelada" {
		t.Fatalf("GetRecurrences = %+v, %v, want the cancellation", got, err)
	}
	plain, err := pixautomatic.GetRecurrences(`{"recs":[{"idRec":"` + recurrenceID + `","status":"APROVADA"}]}`)
	if err != nil || plain[0].ReasonCode != nil || plain[0].Reason != nil {
		t.Fatalf("GetRecurrences = %+v, %v, want no reason", plain, err)
	}
}

func TestAChargeNoticeIsReadWithItsAmount(t *testing.T) {
	t.Parallel()
	body := `{"cobsr":[{"idRec":"` + recurrenceID + `","txid":"3136957d93134f2184b369e8f1c0729d","status":"ATIVA",` +
		`"encerramento":{"cancelamento":{"codigo":"C1"}},"valor":{"original":"100.00"}}]}`
	got, err := pixautomatic.GetCharges(body)
	if err != nil || len(got) != 1 {
		t.Fatalf("GetCharges = %v, %v", got, err)
	}
	if got[0].Txid != "3136957d93134f2184b369e8f1c0729d" || *got[0].Amount != "100.00" || *got[0].ReasonCode != "C1" {
		t.Fatalf("charge = %+v", got[0])
	}
	none, err := pixautomatic.GetCharges(`{"cobsr":[{"idRec":"` + recurrenceID + `","txid":"t","status":"s"}]}`)
	if err != nil || none[0].Amount != nil || none[0].Reason != nil {
		t.Fatalf("GetCharges = %+v, %v, want no amount", none, err)
	}
}

// badNotices are bodies that are not the notification of the function fn, with the rule that names them.
func badNotices() []struct {
	name string
	body string
	fn   string
	rule string
} {
	item := `{"idRec":"` + recurrenceID + `","status":"APROVADA"}`
	return []struct {
		name string
		body string
		fn   string
		rule string
	}{
		{"not JSON", `{`, fnGetRecurrences, ruleR14},
		{"invalid UTF-8", "{\"recs\":[\"\xff\"]}", fnGetRecurrences, ruleR14},
		{"no list recs", `{"cobsr":[]}`, fnGetRecurrences, ruleR15},
		{"recs is not a list", `{"recs":{}}`, fnGetRecurrences, ruleR15},
		{"an item that is not an object", `{"recs":[1]}`, fnGetRecurrences, ruleR14},
		{"a missing status", `{"recs":[{"idRec":"` + recurrenceID + `"}]}`, fnGetRecurrences, ruleR14},
		{
			"an encerramento that is not an object", `{"recs":[{"idRec":"x","status":"s","encerramento":[]}]}`,
			fnGetRecurrences, ruleR14,
		},
		{
			"an empty reason code", `{"recs":[{"idRec":"x","status":"s","encerramento":{"rejeicao":{"codigo":""}}}]}`,
			fnGetRecurrences, ruleR14,
		},
		{"no list cobsr", `{"recs":[` + item + `]}`, fnGetCharges, ruleR16},
		{"a charge without its txid", `{"cobsr":[{"idRec":"x","status":"s"}]}`, fnGetCharges, ruleR14},
		{
			"an amount with one place", `{"cobsr":[{"idRec":"x","status":"s","txid":"t","valor":{"original":"1.5"}}]}`,
			fnGetCharges, ruleR14,
		},
	}
}

func TestABodyThatIsNotANoticeIsInvalidInput(t *testing.T) {
	t.Parallel()
	for _, c := range badNotices() {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			var err error
			if c.fn == fnGetRecurrences {
				_, err = pixautomatic.GetRecurrences(c.body)
			} else {
				_, err = pixautomatic.GetCharges(c.body)
			}
			wantError(t, err, brasilinterface.KindInvalidInput, c.fn, "", c.rule)
		})
	}
}
