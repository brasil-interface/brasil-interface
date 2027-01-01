// Package docnumber checks a CNPJ (cnpj.R7), a CPF and an NF-e key: this module does not depend on the core one.
package docnumber

import (
	"regexp"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
)

var (
	cnpj   = regexp.MustCompile(`^[0-9A-Z]{12}\d{2}$`)
	cpf    = regexp.MustCompile(`^\d{11}$`)
	nfeKey = regexp.MustCompile(`^\d{6}[0-9A-Z]{12}\d{26}$`)
)

// CnpjOf is the 14 characters of a valid CNPJ, letters included, or false.
func CnpjOf(value string) (string, bool) {
	text := bare(value, " ./-")
	return text, cnpj.MatchString(text) && digitsMatch(text, 2, 8)
}

// CpfOf is the 11 digits of a valid CPF, or false. Eleven equal digits are no CPF.
func CpfOf(value string) (string, bool) {
	text := bare(value, " .-")
	return text, cpf.MatchString(text) && strings.Trim(text, text[:1]) != "" && digitsMatch(text, 2, 10)
}

// NfeKeyOf is the 44 characters of a valid NF-e key, of any model, or false.
func NfeKeyOf(value string) (string, bool) {
	text := bare(value, " ")
	return text, nfeKey.MatchString(text) && digitsMatch(text, 1, 8)
}

// bare is value without its mask, in capital letters, or empty when it is too long (C-NORM-8). Only ASCII letters
// change: strings.ToUpper would also turn others into ASCII ones.
func bare(value, separators string) string {
	if client.OverCap(value) {
		return ""
	}
	return strings.Map(func(r rune) rune {
		if r >= 'a' && r <= 'z' {
			return r - 'a' + 'A'
		}
		return r
	}, client.Plain(value, separators))
}

// digitsMatch reports whether the last count characters are the check digits of what comes before each.
func digitsMatch(text string, count, cycle int) bool {
	for at := len(text) - count; at < len(text); at++ {
		if text[at] != checkDigit(text[:at], cycle) {
			return false
		}
	}
	return true
}

// checkDigit is the mod-11 digit. The weights start at 2 on the right, and again after cycle.
func checkDigit(body string, cycle int) byte {
	total := 0
	for i := range len(body) {
		total += int(body[len(body)-1-i]-'0') * (i%cycle + 2)
	}
	if rest := total % 11; rest > 1 {
		return "0123456789"[11-rest]
	}
	return '0'
}
