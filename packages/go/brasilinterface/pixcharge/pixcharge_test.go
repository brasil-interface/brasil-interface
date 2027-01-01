package pixcharge_test

import (
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/pixcharge"
)

// receiver is a Pix key of an e-mail address, so no secret scanner reads it as a key.
const (
	receiver         = "cobranca@example.com"
	fnBuildImmediate = "pixCharge.buildImmediate"
	fnBuildDue       = "pixCharge.buildDue"
)

// ptr is a pointer to s, for an optional field.
func ptr(s string) *string {
	return &s
}

// dueCharge is a charge with a due date that is valid, to change one field of.
func dueCharge() pixcharge.DueChargeInput {
	return pixcharge.DueChargeInput{
		Receiver:   receiver,
		Amount:     "37.00",
		DueDate:    "2026-07-31",
		PayerTaxId: "11222333000181",
		PayerName:  "Empresa de Alimentos SA",
	}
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

// sameJSON checks that body is JSON with the same value as want.
func sameJSON(t *testing.T, body, want string) {
	t.Helper()
	var got, expected any
	if err := json.Unmarshal([]byte(body), &got); err != nil {
		t.Fatalf("body is not JSON: %v\n%s", err, body)
	}
	if err := json.Unmarshal([]byte(want), &expected); err != nil {
		t.Fatalf("want is not JSON: %v", err)
	}
	if !reflect.DeepEqual(got, expected) {
		t.Fatalf("body = %s\nwant %s", body, want)
	}
}

func TestAnImmediateChargeIsJSONThatReadsBack(t *testing.T) {
	t.Parallel()
	name := `Ana "Naná" \ Souza`
	body, err := pixcharge.BuildImmediate(pixcharge.ImmediateChargeInput{
		Receiver:   receiver,
		Amount:     "37.00",
		PayerTaxId: ptr("11222333000181"),
		PayerName:  &name,
	})
	if err != nil {
		t.Fatal(err)
	}
	sameJSON(t, body, `{"calendario":{"expiracao":86400},"devedor":{"cnpj":"11222333000181",`+
		`"nome":"Ana \"Naná\" \\ Souza"},"valor":{"original":"37.00"},"chave":"cobranca@example.com"}`)
}

func TestAChargeWithDueDateIsJSONThatReadsBack(t *testing.T) {
	t.Parallel()
	in := dueCharge()
	in.FineType, in.FineValue = ptr("2"), ptr("2")
	in.InterestType, in.InterestValue = ptr("3"), ptr("1")
	in.DiscountType, in.DiscountValue, in.DiscountDate = ptr("1"), ptr("5.5"), ptr("2026-07-20")
	body, err := pixcharge.BuildDue(&in)
	if err != nil {
		t.Fatal(err)
	}
	sameJSON(t, body, `{"calendario":{"dataDeVencimento":"2026-07-31","validadeAposVencimento":30},`+
		`"devedor":{"cnpj":"11222333000181","nome":"Empresa de Alimentos SA"},"valor":{"original":"37.00",`+
		`"multa":{"modalidade":2,"valorPerc":"2.00"},"juros":{"modalidade":3,"valorPerc":"1.00"},`+
		`"desconto":{"modalidade":1,"descontoDataFixa":[{"data":"2026-07-20","valorPerc":"5.50"}]}},`+
		`"chave":"cobranca@example.com"}`)
}

func TestAPayerThatIsNotUTF8IsNotText(t *testing.T) {
	t.Parallel()
	in := dueCharge()
	in.PayerName = "\xff"
	_, err := pixcharge.BuildDue(&in)
	wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "payerName", "pixCharge.R3")
	in.PayerTaxId = "\xff"
	_, err = pixcharge.BuildDue(&in)
	wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "payerTaxId", "pixCharge.R3")
}

func TestAFieldWithoutItsPartnerIsFirstRefusedAsNotText(t *testing.T) {
	t.Parallel()
	bad := "\xff"
	in := dueCharge()
	in.FineType, in.FineValue = nil, &bad
	_, err := pixcharge.BuildDue(&in)
	wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "fineValue", "pixCharge.R3")
	_, err = pixcharge.BuildImmediate(pixcharge.ImmediateChargeInput{
		Receiver: receiver, Amount: "1.00", PayerName: &bad,
	})
	wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildImmediate, "payerName", "pixCharge.R3")
}

func TestFieldsThatAreNotUTF8AreNotText(t *testing.T) {
	t.Parallel()
	bad, one := "\xff", "1"
	cases := []struct {
		name string
		run  func(t *testing.T)
	}{
		{"an expiration", func(t *testing.T) {
			t.Helper()
			_, err := pixcharge.BuildImmediate(pixcharge.ImmediateChargeInput{
				Receiver: receiver, Amount: "1.00", Expiration: &bad,
			})
			wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildImmediate, "expiration", "pixCharge.R3")
		}},
		{"a validity", func(t *testing.T) {
			t.Helper()
			in := dueCharge()
			in.ValidityDays = &bad
			_, err := pixcharge.BuildDue(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "validityDays", "pixCharge.R3")
		}},
		{"a fine type", func(t *testing.T) {
			t.Helper()
			in := dueCharge()
			in.FineType = &bad
			_, err := pixcharge.BuildDue(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "fineType", "pixCharge.R3")
		}},
		{"a fine value", func(t *testing.T) {
			t.Helper()
			in := dueCharge()
			in.FineType, in.FineValue = &one, &bad
			_, err := pixcharge.BuildDue(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "fineValue", "pixCharge.R3")
		}},
		{"a discount date", func(t *testing.T) {
			t.Helper()
			in := dueCharge()
			in.DiscountType, in.DiscountValue, in.DiscountDate = &one, ptr("1.00"), &bad
			_, err := pixcharge.BuildDue(&in)
			wantError(t, err, brasilinterface.KindInvalidArgument, fnBuildDue, "discountDate", "pixCharge.R3")
		}},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			c.run(t)
		})
	}
}

func TestAnErrorNamesTheFieldAndTheRule(t *testing.T) {
	t.Parallel()
	in := dueCharge()
	in.DiscountDate = ptr("2026-07-20")
	_, err := pixcharge.BuildDue(&in)
	wantError(t, err, brasilinterface.KindInvalidArgument, "pixCharge.buildDue", "discountDate", "pixCharge.R15")
}

func TestTheClosedDaysAreNotChanged(t *testing.T) {
	t.Parallel()
	closed := []string{"2026-08-03", "2026-07-31"}
	before := slices.Clone(closed)
	last, err := pixcharge.GetLastPaymentDate("2026-07-31", 0, closed)
	if err != nil || last != "2026-08-04" {
		t.Fatalf("GetLastPaymentDate = %q, %v, want 2026-08-04", last, err)
	}
	if !slices.Equal(closed, before) {
		t.Fatalf("closed days = %q, were %q", closed, before)
	}
}

func TestANilChargeIsRefused(t *testing.T) {
	t.Parallel()
	_, err := pixcharge.BuildDue(nil)
	wantError(t, err, brasilinterface.KindInvalidArgument, "pixCharge.buildDue", "fields", "pixCharge.R3")
}

func TestAUfOnHoldIsUnsupported(t *testing.T) {
	t.Parallel()
	_, err := pixcharge.GetLastPaymentDate("2026-07-31", 0, nil, pixcharge.WithUf("ES"))
	wantError(t, err, brasilinterface.KindUnsupported, "pixCharge.getLastPaymentDate", "", "pixCharge.R17")
}
