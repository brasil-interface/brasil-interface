package docnumber_test

import (
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/docnumber"
)

// Every value with one character changed is refused.
func TestReadsANumber(t *testing.T) {
	t.Parallel()
	const key = "35261211222333000181550010000000011000000018"
	for _, c := range []struct {
		name         string
		read         func(string) (string, bool)
		good, masked string
	}{
		{"CNPJ with letters", docnumber.CnpjOf, "12ABC34501DE35", "12.abc.345/01de-35"},
		{"CNPJ", docnumber.CnpjOf, "11222333000181", " 11.222.333/0001-81\u00a0"},
		{"CPF", docnumber.CpfOf, "11144477735", "111.444.777-35"},
		{"another CPF", docnumber.CpfOf, "52998224725", "529.982.247-25"},
		{"NF-e key", docnumber.NfeKeyOf, key, "3526 1211 2223 3300 0181 5500 1000 0000 0110 0000 0018"},
	} {
		t.Run(c.name, func(t *testing.T) {
			t.Parallel()
			got, ok := c.read(c.good)
			fromMask, okMask := c.read(c.masked)
			if !ok || !okMask || got != c.good || fromMask != c.good {
				t.Errorf("read = %q, %v and %q, %v", got, ok, fromMask, okMask)
			}
			wantNone(t, c.read, spoiled(c.good))
		})
	}
}

func wantNone(t *testing.T, read func(string) (string, bool), values []string) {
	t.Helper()
	for _, value := range values {
		if got, ok := read(value); ok {
			t.Errorf("%q = %q", value, got)
		}
	}
}

// spoiled is good made longer or shorter, and with each of its characters changed.
func spoiled(good string) []string {
	bad := append(make([]string, 0, 6+len(good)),
		"", good[1:], good+"0", good+"\n0", good+strings.Repeat(" ", 257), good[:3]+"_"+good[3:])
	for i := range good {
		other := "1"
		if good[i] == '1' {
			other = "2"
		}
		bad = append(bad, good[:i]+other+good[i+1:])
	}
	return bad
}

// Eleven equal digits are no CPF, though the check digits are right.
func TestRefusesACpfOfOneDigit(t *testing.T) {
	t.Parallel()
	for _, digit := range "0123456789" {
		if _, ok := docnumber.CpfOf(strings.Repeat(string(digit), 11)); ok {
			t.Errorf("a CPF of %c", digit)
		}
	}
}

// U+017F in capital is S, and would make another text a number (C-NORM).
func TestFoldsOnlyASCIILetters(t *testing.T) {
	t.Parallel()
	if got, ok := docnumber.CnpjOf("12.\u017fbc.345/01de-35"); ok {
		t.Errorf("CNPJ = %q", got)
	}
	if got, ok := docnumber.CpfOf("1234567890\u0669"); ok {
		t.Errorf("CPF = %q", got)
	}
}
