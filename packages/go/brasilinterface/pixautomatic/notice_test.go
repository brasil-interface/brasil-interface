package pixautomatic_test

import (
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixautomatic"
)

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
