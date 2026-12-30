// Package nfecheck checks access key, issuer/recipient documents, and MOC 7.0 Anexo I W16-10 total over already-read
// NF-e fields (nfeCheck.R1 to nfeCheck.R4).
package nfecheck

import (
	"math/big"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cfop"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cnpj"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cpf"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/csosn"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/cst"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/ncm"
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

var (
	itemScale = big.NewInt(1_000_000_000_000) // 10^12 (10^4 * 10^10 / 10^2)
	bigOne    = big.NewInt(1)
	bigNegOne = big.NewInt(-1)
)

func parseDecimalScaled(value string, maxInt, maxFrac int) (*big.Int, bool) {
	s := norm.Trim(value)
	intPart, fracPart, hasDot := strings.Cut(s, ".")
	if hasDot && fracPart == "" {
		return nil, false
	}
	if intPart == "" || len(intPart) > maxInt || len(fracPart) > maxFrac {
		return nil, false
	}
	if !norm.Digits(intPart) || !norm.Digits(fracPart) {
		return nil, false
	}
	digits := intPart + fracPart + strings.Repeat("0", maxFrac-len(fracPart))
	n, ok := new(big.Int).SetString(digits, 10)
	return n, ok
}

func roundHalfEvenDiv(numerator, denom *big.Int) *big.Int {
	q, r := new(big.Int).QuoRem(numerator, denom, new(big.Int))
	twice := new(big.Int).Lsh(r, 1)
	cmp := twice.Cmp(denom)
	if cmp > 0 || (cmp == 0 && q.Bit(0) == 1) {
		q.Add(q, bigOne)
	}
	return q
}

// CheckItem validates NCM, CFOP, CST/CSOSN, and item total (qCom * vUnCom vs vProd with R$ 0.01 tolerance per
// MOC 7.0 I11-10) of one NF-e item, returning issue codes in the fixed order of nfeCheck.R4.
func CheckItem(ncmCode, cfopCode, taxSituation, quantity, unitPrice string, itemTotalCents int64) []string {
	issues := []string{}
	if !ncm.IsValid(ncmCode) {
		issues = append(issues, "invalid_ncm")
	}
	if !cfop.IsValid(cfopCode) {
		issues = append(issues, "invalid_cfop")
	}
	if !cst.IsValid(taxSituation) && !csosn.IsValid(taxSituation) {
		issues = append(issues, "invalid_tax_situation")
	}
	qScaled, qOK := parseDecimalScaled(quantity, 11, 4)
	uScaled, uOK := parseDecimalScaled(unitPrice, 11, 10)
	if !qOK || !uOK || itemTotalCents < 0 {
		issues = append(issues, "negative_amount")
	} else {
		product := new(big.Int).Mul(qScaled, uScaled)
		expectedCents := roundHalfEvenDiv(product, itemScale)
		diff := expectedCents.Sub(expectedCents, big.NewInt(itemTotalCents))
		if diff.Cmp(bigOne) > 0 || diff.Cmp(bigNegOne) < 0 {
			issues = append(issues, "item_total_mismatch")
		}
	}
	return issues
}
