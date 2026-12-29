// Package nfecheck checks access key, issuer/recipient documents, and MOC 7.0 Anexo I W16-10 total over already-read
// NF-e fields (nfeCheck.R1 to nfeCheck.R3).
package nfecheck

import (
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nfekey"
)

// ExpectedTotal computes the expected NF-e total (vNF, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, R2).
// Any negative amount returns invalid_input with rule nfeCheck.R1.
func ExpectedTotal(productsTotalCents, discountCents, icmsDesonCents, additionsCents int64) (int64, error) {
	if productsTotalCents < 0 || discountCents < 0 || icmsDesonCents < 0 || additionsCents < 0 {
		return 0, norm.Fail(
			brasilinterface.KindInvalidInput,
			"nfeCheck.expectedTotal",
			"",
			"nfeCheck.R1",
			"all monetary amounts must be non-negative integers in cents",
		)
	}
	return productsTotalCents - discountCents - icmsDesonCents + additionsCents, nil
}

// Check validates access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields,
// returning issue codes in the fixed order of nfeCheck.R3.
func Check(
	accessKey, issuerCnpj, recipientDocument string,
	productsTotalCents, discountCents, icmsDesonCents, additionsCents, invoiceTotalCents int64,
) []string {
	issues := []string{}
	keyValid := nfekey.IsValid(accessKey)
	if !keyValid {
		issues = append(issues, "invalid_access_key")
	}
	issuerValid := cnpj.IsValid(issuerCnpj)
	if !issuerValid {
		issues = append(issues, "invalid_issuer_cnpj")
	}
	if keyValid && issuerValid {
		info, keyErr := nfekey.GetInfo(accessKey)
		canonicalIssuer, issuerErr := cnpj.Parse(issuerCnpj)
		if keyErr == nil && issuerErr == nil && info.Issuer != canonicalIssuer {
			issues = append(issues, "issuer_key_mismatch")
		}
	}
	if strings.TrimSpace(recipientDocument) != "" && !cpf.IsValid(recipientDocument) && !cnpj.IsValid(recipientDocument) {
		issues = append(issues, "invalid_recipient_document")
	}
	if productsTotalCents < 0 || discountCents < 0 || icmsDesonCents < 0 || additionsCents < 0 || invoiceTotalCents < 0 {
		issues = append(issues, "negative_amount")
	} else {
		expected := productsTotalCents - discountCents - icmsDesonCents + additionsCents
		if invoiceTotalCents != expected {
			issues = append(issues, "total_mismatch")
		}
	}
	return issues
}
