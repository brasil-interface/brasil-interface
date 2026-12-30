package testperson_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cep"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/municipality"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/phone"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/testperson"
)

// wantError fails the test unless err is a library error of kind that names rule.
func wantError(t *testing.T, err error, kind brasilinterface.Kind, rule string) {
	t.Helper()
	var lib *brasilinterface.Error
	if !errors.As(err, &lib) || lib.Kind != kind || lib.Rule != rule {
		t.Errorf("error = %v, want %s %s", err, kind, rule)
	}
}

func TestFromSeedGivesTheSamePersonForTheSameSeed(t *testing.T) {
	t.Parallel()
	one, err := testperson.FromSeed(1)
	again, errAgain := testperson.FromSeed(1)
	next, errNext := testperson.FromSeed(2)
	if err != nil || errAgain != nil || errNext != nil {
		t.Fatalf("errors %v, %v, %v", err, errAgain, errNext)
	}
	if one != again {
		t.Errorf("seed 1 gave %+v, then %+v", one, again)
	}
	if one == next {
		t.Error("seeds 1 and 2 gave the same person")
	}
}

func TestFromSeedGivesFieldsThatFitEachOther(t *testing.T) {
	t.Parallel()
	for seed := int64(1); seed <= 500; seed++ {
		p, err := testperson.FromSeed(seed)
		if err != nil {
			t.Fatalf("seed %d: %v", seed, err)
		}
		wantFit(t, seed, &p)
	}
}

// wantFit fails the test for each group of fields of p that does not fit the others.
func wantFit(t *testing.T, seed int64, p *testperson.FakePerson) {
	t.Helper()
	if !cpf.IsValid(p.Cpf) || !phone.IsValidMobile(p.Phone) {
		t.Errorf("seed %d: cpf %s or phone %s is not valid", seed, p.Cpf, p.Phone)
	}
	if st, err := cep.GetState(p.Cep); err != nil || st.Uf != p.Uf {
		t.Errorf("seed %d: cep %s is not in %s", seed, p.Cep, p.Uf)
	}
	if m, ok := municipality.GetByCode(p.MunicipalityCode); !ok || m.Name != p.City || m.Uf != p.Uf {
		t.Errorf("seed %d: municipality %s is not %s of %s", seed, p.MunicipalityCode, p.City, p.Uf)
	}
	if strings.Fields(p.Name)[1] != strings.Fields(p.MotherName)[1] {
		t.Errorf("seed %d: %q and %q do not share the mother's surname", seed, p.Name, p.MotherName)
	}
}

func TestFromSeedRefusesASeedOutOfRange(t *testing.T) {
	t.Parallel()
	for _, seed := range []int64{-1, 0, 2147483647} {
		_, err := testperson.FromSeed(seed)
		wantError(t, err, brasilinterface.KindInvalidInput, "testPerson.R1")
	}
}
