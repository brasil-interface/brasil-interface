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

// Input holds already-read header fields of an NF-e for Check.
type Input struct {
	AccessKey          string `json:"accessKey"`
	IssuerCnpj         string `json:"issuerCnpj"`
	RecipientDocument  string `json:"recipientDocument"`
	ProductsTotalCents int64  `json:"productsTotalCents"`
	DiscountCents      int64  `json:"discountCents"`
	IcmsDesonCents     int64  `json:"icmsDesonCents"`
	AdditionsCents     int64  `json:"additionsCents"`
	InvoiceTotalCents  int64  `json:"invoiceTotalCents"`
}

// ItemInput holds already-read fields of one NF-e item for CheckItem.
type ItemInput struct {
	NcmCode        string `json:"ncmCode"`
	CfopCode       string `json:"cfopCode"`
	TaxSituation   string `json:"taxSituation"`
	Quantity       string `json:"quantity"`
	UnitPrice      string `json:"unitPrice"`
	ItemTotalCents int64  `json:"itemTotalCents"`
}

// ExpectedTotal computes the expected NF-e total (vNF, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, R2).
// Any negative amount returns invalid_input with rule nfeCheck.R1.
// Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
// NT 2013/005 for vICMSDeson) or NT 2025.002's W60 (vNFTot with IBS/CBS/IS).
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
// Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
// NT 2013/005 for vICMSDeson) or NT 2025.002's W60 (vNFTot with IBS/CBS/IS).
// A nil record is checked as an empty one.
func Check(in *Input) []string {
	if in == nil {
		in = &Input{}
	}
	issues := []string{}
	keyValid := nfekey.IsValid(in.AccessKey)
	if !keyValid {
		issues = append(issues, "invalid_access_key")
	}
	issuerValid := cnpj.IsValid(in.IssuerCnpj)
	if !issuerValid {
		issues = append(issues, "invalid_issuer_cnpj")
	}
	if keyValid && issuerValid && issuerKeyMismatch(in.AccessKey, in.IssuerCnpj) {
		issues = append(issues, "issuer_key_mismatch")
	}
	if isInvalidRecipient(in.RecipientDocument) {
		issues = append(issues, "invalid_recipient_document")
	}
	if issue := checkTotals(in); issue != "" {
		issues = append(issues, issue)
	}
	return issues
}

func issuerKeyMismatch(accessKey, issuerCnpj string) bool {
	info, keyErr := nfekey.GetInfo(accessKey)
	canonicalIssuer, issuerErr := cnpj.Parse(issuerCnpj)
	return keyErr == nil && issuerErr == nil && info.Issuer != canonicalIssuer
}

func isInvalidRecipient(doc string) bool {
	return strings.TrimSpace(doc) != "" && !cpf.IsValid(doc) && !cnpj.IsValid(doc)
}

func checkTotals(in *Input) string {
	if in.ProductsTotalCents < 0 || in.DiscountCents < 0 ||
		in.IcmsDesonCents < 0 || in.AdditionsCents < 0 || in.InvoiceTotalCents < 0 {
		return "negative_amount"
	}
	expected := in.ProductsTotalCents - in.DiscountCents - in.IcmsDesonCents + in.AdditionsCents
	if in.InvoiceTotalCents != expected {
		return "total_mismatch"
	}
	return ""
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
// A nil record is checked as an empty one.
func CheckItem(in *ItemInput) []string {
	if in == nil {
		in = &ItemInput{}
	}
	issues := []string{}
	if !ncm.IsValid(in.NcmCode) {
		issues = append(issues, "invalid_ncm")
	}
	if !cfop.IsValid(in.CfopCode) {
		issues = append(issues, "invalid_cfop")
	}
	if !cst.IsValid(in.TaxSituation) && !csosn.IsValid(in.TaxSituation) {
		issues = append(issues, "invalid_tax_situation")
	}
	if issue := checkItemTotal(in.Quantity, in.UnitPrice, in.ItemTotalCents); issue != "" {
		issues = append(issues, issue)
	}
	return issues
}

func checkItemTotal(quantity, unitPrice string, itemTotalCents int64) string {
	qScaled, qOK := parseDecimalScaled(quantity, 11, 4)
	uScaled, uOK := parseDecimalScaled(unitPrice, 11, 10)
	if !qOK || !uOK || itemTotalCents < 0 {
		return "invalid_amount"
	}
	product := new(big.Int).Mul(qScaled, uScaled)
	expectedCents := roundHalfEvenDiv(product, itemScale)
	diff := expectedCents.Sub(expectedCents, big.NewInt(itemTotalCents))
	if diff.Cmp(bigOne) > 0 || diff.Cmp(bigNegOne) < 0 {
		return "item_total_mismatch"
	}
	return ""
}
