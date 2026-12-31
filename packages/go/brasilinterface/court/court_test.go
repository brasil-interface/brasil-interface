package court_test

import (
	"slices"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/court"
)

func TestGetFindsACodeWithAnySeparators(t *testing.T) {
	t.Parallel()

	want := court.Info{
		Code: "826", Branch: "8", Court: "26", Acronym: "TJSP", Name: "Tribunal de Justiça de São Paulo",
	}
	for _, v := range []string{"8.26", "826", "8-26", " 8 26 ", "8..26", "826" + strings.Repeat(" ", 253)} {
		if got, ok := court.Get(v); !ok || got != want {
			t.Errorf("Get(%q) = %+v, %v; want %+v, true", v, got, ok, want)
		}
		if !court.IsValid(v) {
			t.Errorf("IsValid(%q) = false, want true", v)
		}
	}
}

func TestGetFollowsTheAnnexOrderOfTheStates(t *testing.T) {
	t.Parallel()

	for v, want := range map[string]string{"6.25": "TRE-SE", "6.26": "TRE-SP"} {
		if got, _ := court.Get(v); got.Acronym != want {
			t.Errorf("Get(%q).Acronym = %q, want %q", v, got.Acronym, want)
		}
	}
}

func TestGetFindsNothingElse(t *testing.T) {
	t.Parallel()

	rejected := []string{
		"4.07", "6.90", "8.28", "9.14", "8/26", "82", "8260", "８２６", "", "826" + strings.Repeat(" ", 254),
	}
	for _, v := range rejected {
		if got, ok := court.Get(v); ok || got != (court.Info{}) {
			t.Errorf("Get(%q) = %+v, %v; want none", v, got, ok)
		}
		if court.IsValid(v) {
			t.Errorf("IsValid(%q) = true, want false", v)
		}
	}
}

func TestListIsInCodeOrder(t *testing.T) {
	t.Parallel()

	all := court.List()
	if len(all) != 107 {
		t.Fatalf("List() has %d rows, want 107", len(all))
	}
	if !slices.IsSortedFunc(all, func(a, b court.Info) int { return strings.Compare(a.Code, b.Code) }) {
		t.Fatal("List() is not in code order")
	}
}
