package cnestype_test

import (
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnestype"
)

const postoDeSaude = "POSTO DE SAUDE"

func TestIsValid(t *testing.T) {
	t.Parallel()
	valid := []string{
		"01", "02", "22", "73", "85",
		"1", "2", "4", "5", "7",
		" 01 ", "\n73\n", " 1 ",
		"01" + strings.Repeat(" ", 254),
		"1" + strings.Repeat(" ", 255),
	}
	for _, v := range valid {
		if !cnestype.IsValid(v) {
			t.Errorf("IsValid(%q) = false, want true", v)
		}
	}
	invalid := []string{
		"00", "03", "06", "99", "0", "3", "6", "9",
		"", "   ", "001", "0 1", "1a", "A1", "01.",
		"０１", "٠١", "１",
		"01" + strings.Repeat(" ", 255),
		"\xff",
	}
	for _, v := range invalid {
		if cnestype.IsValid(v) {
			t.Errorf("IsValid(%q) = true, want false", v)
		}
	}
}

func TestGetFound(t *testing.T) {
	t.Parallel()
	cases := []struct {
		input string
		want  cnestype.Info
	}{
		{"01", cnestype.Info{Code: "01", Description: postoDeSaude}},
		{"22", cnestype.Info{Code: "22", Description: "CONSULTORIO ISOLADO"}},
		{"73", cnestype.Info{Code: "73", Description: "PRONTO ATENDIMENTO"}},
		{"85", cnestype.Info{Code: "85", Description: "CENTRO DE IMUNIZACAO"}},
		{"1", cnestype.Info{Code: "01", Description: postoDeSaude}},
		{"7", cnestype.Info{Code: "07", Description: "HOSPITAL ESPECIALIZADO"}},
		{" 01 ", cnestype.Info{Code: "01", Description: postoDeSaude}},
		{" 5 ", cnestype.Info{Code: "05", Description: "HOSPITAL GERAL"}},
	}
	for _, tc := range cases {
		got, ok := cnestype.Get(tc.input)
		if !ok || got != tc.want {
			t.Fatalf("Get(%q) = %+v, %v, want %+v, true", tc.input, got, ok, tc.want)
		}
	}
}

func TestGetNotFound(t *testing.T) {
	t.Parallel()
	cases := []string{
		"00", "03", "99", "3", "001", "0 1", "", "   ",
		"０１", "01" + strings.Repeat(" ", 255), "\xff",
	}
	for _, v := range cases {
		if _, ok := cnestype.Get(v); ok {
			t.Errorf("Get(%q) found, want none", v)
		}
	}
}

func TestList(t *testing.T) {
	t.Parallel()
	got := cnestype.List()
	if len(got) != 39 {
		t.Fatalf("len(List()) = %d, want 39", len(got))
	}
	wantFirst := cnestype.Info{Code: "01", Description: postoDeSaude}
	wantLast := cnestype.Info{Code: "85", Description: "CENTRO DE IMUNIZACAO"}
	if got[0] != wantFirst {
		t.Fatalf("List()[0] = %+v, want %+v", got[0], wantFirst)
	}
	if got[len(got)-1] != wantLast {
		t.Fatalf("List()[%d] = %+v, want %+v", len(got)-1, got[len(got)-1], wantLast)
	}
	for i := 1; i < len(got); i++ {
		if got[i-1].Code >= got[i].Code {
			t.Fatalf("List() not strictly ascending at %d: %q >= %q", i, got[i-1].Code, got[i].Code)
		}
	}
	got[0].Code = "XX"
	if again := cnestype.List(); again[0] != wantFirst {
		t.Fatalf("List() mutated by caller: got %+v, want %+v", again[0], wantFirst)
	}
}
