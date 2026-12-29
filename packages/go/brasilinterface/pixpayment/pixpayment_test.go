package pixpayment_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixcharge"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixpayment"
)

const (
	fnBuildRefund = "pixPayment.buildRefund"
	fnGetPayments = "pixPayment.getPayments"
	fnGetRefunds  = "pixPayment.getRefunds"
	fnGetCharges  = "pixPayment.getCharges"
	ruleR1        = "pixPayment.R1"
	ruleR2        = "pixPayment.R2"
	ruleR3        = "pixPayment.R3"
	ruleR4        = "pixPayment.R4"
	ruleR5        = "pixPayment.R5"
	ruleR6        = "pixPayment.R6"
	ruleR7        = "pixPayment.R7"
	ruleR8        = "pixPayment.R8"
	amountOne     = "1.00"
	fieldAmount   = "amount"
	fieldDesc     = "description"
	fieldNature   = "nature"
	// pix is a Pix of a notification, without refunds.
	pix = `{"endToEndId":"E12345678202009091221abcdef12345","valor":"110.00","horario":"2020-09-09T20:15:00.358Z"}`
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

// decodeObject is the JSON object of body, for a body that must be one.
func decodeObject(t *testing.T, body string) map[string]any {
	t.Helper()
	var got map[string]any
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatalf("body is not JSON: %v\n%s", err, body)
	}
	return got
}

func TestARefundIsJSONThatReadsBack(t *testing.T) {
	t.Parallel()
	description := `Troco "devolvido" \`
	body, err := pixpayment.BuildRefund(pixpayment.RefundInput{Amount: "7.9", Description: &description})
	if err != nil {
		t.Fatal(err)
	}
	want := map[string]any{"valor": "7.90", "descricao": description}
	if got := decodeObject(t, body); !reflect.DeepEqual(got, want) {
		t.Fatalf("body = %s, want %v", body, want)
	}
}

func TestAnOptionalRefundFieldIsWrittenOnlyWhenGiven(t *testing.T) {
	t.Parallel()
	body, err := pixpayment.BuildRefund(pixpayment.RefundInput{Amount: amountOne, Nature: ptr("RETIRADA")})
	if err != nil {
		t.Fatal(err)
	}
	if body != `{"valor":"1.00","natureza":"RETIRADA"}` {
		t.Fatalf("body = %s", body)
	}
}

// badRefunds are refunds that are wrong, each with the field and rule that name it.
func badRefunds() []struct {
	name  string
	in    pixpayment.RefundInput
	field string
	rule  string
} {
	long := strings.Repeat("a", 141)
	return []struct {
		name  string
		in    pixpayment.RefundInput
		field string
		rule  string
	}{
		{"an amount with three places", pixpayment.RefundInput{Amount: "1.505"}, fieldAmount, ruleR2},
		{"a zero amount", pixpayment.RefundInput{Amount: "0.00"}, fieldAmount, ruleR2},
		{"an unknown nature", pixpayment.RefundInput{Amount: amountOne, Nature: ptr("OUTRA")}, fieldNature, ruleR3},
		{"an empty description", pixpayment.RefundInput{Amount: amountOne, Description: ptr("")}, fieldDesc, ruleR4},
		{
			"a description with a line break",
			pixpayment.RefundInput{Amount: amountOne, Description: ptr("a\nb")},
			fieldDesc, ruleR4,
		},
		{
			"a description of 141 characters",
			pixpayment.RefundInput{Amount: amountOne, Description: &long},
			fieldDesc, ruleR4,
		},
		{
			"an amount that is not UTF-8",
			pixpayment.RefundInput{Amount: "\xff"},
			fieldAmount, ruleR1,
		},
		{
			"a nature that is not UTF-8",
			pixpayment.RefundInput{Amount: amountOne, Nature: ptr("\xff")},
			fieldNature, ruleR1,
		},
		{
			"a description that is not UTF-8",
			pixpayment.RefundInput{Amount: amountOne, Description: ptr("\xff")},
			fieldDesc, ruleR1,
		},
	}
}

func TestAWrongRefundNamesTheFieldAndTheRule(t *testing.T) {
	t.Parallel()
	for _, c := range badRefunds() {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			_, err := pixpayment.BuildRefund(c.in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildRefund, c.field, c.rule)
		})
	}
}

func TestAPaymentAndItsRefundsComeFromTheSameBody(t *testing.T) {
	t.Parallel()
	refund := `{"id":"1","rtrId":"D12345678202009091221abcdf098765","valor":"10.00",` +
		`"horario":{"solicitacao":"2020-09-09T20:15:00.358Z"},"status":"EM_PROCESSAMENTO"}`
	body := `{"pix":[` + pix + `,{"endToEndId":"E12345678202009091221abcdef12345","valor":"110.00",` +
		`"horario":"2020-09-09T20:15:00.358Z","devolucoes":[` + refund + `]}]}`
	payments, err := pixpayment.GetPayments(body)
	if err != nil || len(payments) != 2 {
		t.Fatalf("GetPayments = %v, %v, want 2 payments", payments, err)
	}
	refunds, err := pixpayment.GetRefunds(body)
	if err != nil || len(refunds) != 1 {
		t.Fatalf("GetRefunds = %v, %v, want 1 refund", refunds, err)
	}
	if refunds[0].RefundId != "1" || refunds[0].Nature != "ORIGINAL" || refunds[0].SettledAt != nil {
		t.Fatalf("refund = %+v", refunds[0])
	}
}

func TestTheBodyOfAChargeThatWasBuiltIsNotANotification(t *testing.T) {
	t.Parallel()
	body, err := pixcharge.BuildImmediate(pixcharge.ImmediateChargeInput{
		Receiver: "cobranca@example.com", Amount: "1.00",
	})
	if err != nil {
		t.Fatal(err)
	}
	_, err = pixpayment.GetPayments(body)
	wantError(t, err, brasilinterface.KindInvalidInput, fnGetPayments, "", ruleR6)
}

func TestAPixIsReadWithItsOptionalFieldsAsNil(t *testing.T) {
	t.Parallel()
	body := `{"pix":[{"endToEndId":"E1","valor":"1.00","horario":"t","txid":null,"chave":null,"infoPagador":null,` +
		`"status":"not read","extra":1e400}]}`
	got, err := pixpayment.GetPayments(body)
	if err != nil || len(got) != 1 {
		t.Fatalf("GetPayments = %v, %v", got, err)
	}
	if got[0].Txid != nil || got[0].Receiver != nil || got[0].Message != nil {
		t.Fatalf("optional fields = %+v, want nil", got[0])
	}
}

func TestAnEmptyNotificationHasNoPayments(t *testing.T) {
	t.Parallel()
	got, err := pixpayment.GetPayments(" \n{\"pix\":[]}\n ")
	if err != nil || got == nil || len(got) != 0 {
		t.Fatalf("GetPayments = %v, %v, want an empty list", got, err)
	}
}

// badBodies are bodies that are not the notification of the function fn, with the rule that names them.
func badBodies() []struct {
	name string
	body string
	fn   string
	rule string
} {
	return []struct {
		name string
		body string
		fn   string
		rule string
	}{
		{"not JSON", `{"pix":`, fnGetPayments, ruleR5},
		{"a top value that is not an object", `[]`, fnGetPayments, ruleR5},
		{"NaN", `{"pix":[NaN]}`, fnGetPayments, ruleR5},
		{"a second value", `{"pix":[]} {}`, fnGetPayments, ruleR5},
		{"invalid UTF-8", "{\"pix\":[\"\xff\"]}", fnGetPayments, ruleR5},
		{"nesting too deep", strings.Repeat("[", 20000), fnGetPayments, ruleR5},
		{"no list pix", `{}`, fnGetPayments, ruleR6},
		{"pix is not a list", `{"pix":{}}`, fnGetPayments, ruleR6},
		{"an item is not an object", `{"pix":[1]}`, fnGetPayments, ruleR5},
		{"endToEndId is missing", `{"pix":[{"valor":"1.00","horario":"t"}]}`, fnGetPayments, ruleR5},
		{"endToEndId is empty", `{"pix":[{"endToEndId":"","valor":"1.00","horario":"t"}]}`, fnGetPayments, ruleR5},
		{"endToEndId is a number", `{"pix":[{"endToEndId":1,"valor":"1.00","horario":"t"}]}`, fnGetPayments, ruleR5},
		{
			"an amount with one place", `{"pix":[{"endToEndId":"E","valor":"1.5","horario":"t"}]}`, fnGetPayments,
			ruleR5,
		},
		{
			"an amount with 11 digits", `{"pix":[{"endToEndId":"E","valor":"12345678901.00","horario":"t"}]}`,
			fnGetPayments, ruleR5,
		},
		{
			"an empty txid", `{"pix":[{"endToEndId":"E","valor":"1.00","horario":"t","txid":""}]}`, fnGetPayments,
			ruleR5,
		},
		{
			"a refund that is not a list", `{"pix":[{"endToEndId":"E","valor":"1.00","horario":"t","devolucoes":1}]}`,
			fnGetRefunds, ruleR5,
		},
		{"a refund without its time", `{"pix":[{"endToEndId":"E","devolucoes":[{"id":"1","rtrId":"r",` +
			`"valor":"1.00","status":"s"}]}]}`, fnGetRefunds, ruleR5},
		{"a refund that is not an object", `{"pix":[{"endToEndId":"E","devolucoes":[1]}]}`, fnGetRefunds, ruleR5},
		{"no list cobs", `{}`, fnGetCharges, ruleR8},
		{"cobs is not a list", `{"cobs":{}}`, fnGetCharges, ruleR8},
		{"a charge without its txid", `{"cobs":[{"status":"ATIVA"}]}`, fnGetCharges, ruleR5},
		{
			"a charge whose valor is not an object", `{"cobs":[{"txid":"t","status":"s","valor":1}]}`, fnGetCharges,
			ruleR5,
		},
		{
			"a charge with a wrong amount", `{"cobs":[{"txid":"t","status":"s","valor":{"original":"1"}}]}`,
			fnGetCharges, ruleR5,
		},
		{"an empty Pix code", `{"cobs":[{"txid":"t","status":"s","pixCopiaECola":""}]}`, fnGetCharges, ruleR5},
		{"a due charge without its status", `{"cobsv":[{"txid":"t"}]}`, fnGetCharges, ruleR5},
	}
}

func TestABodyThatIsNotAPixNotificationIsInvalidInput(t *testing.T) {
	t.Parallel()
	for _, c := range badBodies() {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			var err error
			switch c.fn {
			case fnGetPayments:
				_, err = pixpayment.GetPayments(c.body)
			case fnGetRefunds:
				_, err = pixpayment.GetRefunds(c.body)
			default:
				_, err = pixpayment.GetCharges(c.body)
			}
			wantError(t, err, brasilinterface.KindInvalidInput, c.fn, "", c.rule)
		})
	}
}

func TestRefundsAreReadWithTheirOptionalFields(t *testing.T) {
	t.Parallel()
	refund := `{"id":"1","rtrId":"r","valor":"10.00","horario":{"liquidacao":"t2"},"status":"DEVOLVIDO",` +
		`"natureza":"RETIRADA","motivo":"n"}`
	body := `{"pix":[{"endToEndId":"E","valor":"1.00","horario":"t","devolucoes":[` + refund + `]}]}`
	refunds, err := pixpayment.GetRefunds(body)
	if err != nil || len(refunds) != 1 {
		t.Fatalf("GetRefunds = %v, %v", refunds, err)
	}
	got := refunds[0]
	if got.Nature != "RETIRADA" || got.SettledAt == nil || *got.SettledAt != "t2" || got.Reason == nil {
		t.Fatalf("refund = %+v", got)
	}
	none, err := pixpayment.GetRefunds(`{"pix":[{"endToEndId":"E","valor":"1.00","horario":"t"}]}`)
	if err != nil || len(none) != 0 {
		t.Fatalf("GetRefunds without refunds = %v, %v", none, err)
	}
}

func TestChargesAreReadImmediateFirstThenDue(t *testing.T) {
	t.Parallel()
	charges := `{"cobs":[{"txid":"t1","status":"CONCLUIDA","valor":{"original":"37.00"},"pixCopiaECola":"c"}],` +
		`"cobsv":[{"txid":"t2","status":"ATIVA"}]}`
	notices, err := pixpayment.GetCharges(charges)
	if err != nil || len(notices) != 2 {
		t.Fatalf("GetCharges = %v, %v", notices, err)
	}
	if notices[0].Type != "immediate" || *notices[0].Amount != "37.00" || *notices[0].PixCode != "c" {
		t.Fatalf("immediate = %+v", notices[0])
	}
	if notices[1].Type != "due" || notices[1].Amount != nil || notices[1].PixCode != nil {
		t.Fatalf("due = %+v", notices[1])
	}
}

func TestABodyHasAtMostAMillionCodePoints(t *testing.T) {
	t.Parallel()
	start := `{"pix":[],"x":"`
	body := start + strings.Repeat("😀", 1_000_000-len(start)-2) + `"}`
	if got, err := pixpayment.GetPayments(body); err != nil || len(got) != 0 {
		t.Fatalf("GetPayments = %v, %v, want no payments", got, err)
	}
	_, err := pixpayment.GetPayments(body + " ")
	wantError(t, err, brasilinterface.KindInvalidInput, fnGetPayments, "", ruleR5)
}

func TestAnEmptyChargeListIsNotAnError(t *testing.T) {
	t.Parallel()
	got, err := pixpayment.GetCharges(`{"cobs":[]}`)
	if err != nil || got == nil || len(got) != 0 {
		t.Fatalf("GetCharges = %v, %v, want an empty list", got, err)
	}
}
