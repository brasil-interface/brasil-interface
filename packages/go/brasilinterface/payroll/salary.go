package payroll

import (
	"math/big"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// FgtsInput holds the input fields for CalculateFgts. Optional fields are nil when not given.
type FgtsInput struct {
	GrossSalary string  `json:"grossSalary"`
	Category    *string `json:"category"`
}

// FgtsResult holds the result of CalculateFgts.
type FgtsResult struct {
	Deposit string `json:"deposit"`
	Rate    string `json:"rate"`
	Act     string `json:"act"`
}

// SalaryInput holds the input fields for CalculateSalary. Optional fields are nil when not given.
type SalaryInput struct {
	GrossSalary     string  `json:"grossSalary"`
	Month           string  `json:"month"`
	Dependents      *int64  `json:"dependents"`
	Alimony         *string `json:"alimony"`
	OtherDeductions *string `json:"otherDeductions"`
	FgtsCategory    *string `json:"fgtsCategory"`
}

// SalaryResult holds the result of CalculateSalary.
type SalaryResult struct {
	GrossSalary string `json:"grossSalary"`
	Inss        string `json:"inss"`
	Irpf        string `json:"irpf"`
	NetSalary   string `json:"netSalary"`
	Fgts        string `json:"fgts"`
}

// CalculateFgts computes the monthly employer FGTS deposit: 8% standard or 2% apprentice (payroll.R1, R6).
func CalculateFgts(input FgtsInput) (FgtsResult, error) {
	const fn = "payroll.calculateFgts"
	gross, err := parseCents(fn, fieldGross, input.GrossSalary)
	if err != nil {
		return FgtsResult{}, err
	}
	ratePct, err := parseFgtsRate(fn, "category", input.Category)
	if err != nil {
		return FgtsResult{}, err
	}
	return computeFgts(gross, ratePct), nil
}

// CalculateSalary computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary (payroll.R1 to R7).
func CalculateSalary(input SalaryInput) (SalaryResult, error) {
	const fn = "payroll.calculateSalary"
	gross, err := parseCents(fn, fieldGross, input.GrossSalary)
	if err != nil {
		return SalaryResult{}, err
	}
	if err := checkMonth(fn, input.Month); err != nil {
		return SalaryResult{}, err
	}
	deductions, err := parseIrpfDeductions(fn, IrpfInput{
		Dependents:      input.Dependents,
		Alimony:         input.Alimony,
		OtherDeductions: input.OtherDeductions,
	})
	if err != nil {
		return SalaryResult{}, err
	}
	ratePct, err := parseFgtsRate(fn, "fgtsCategory", input.FgtsCategory)
	if err != nil {
		return SalaryResult{}, err
	}
	inssTable, err := findInssTable(fn, input.Month)
	if err != nil {
		return SalaryResult{}, err
	}
	irpfTable, _ := findIrpfTable(fn, input.Month)
	inssCents, _ := computeInssCents(gross, inssTable)
	irpfRes := computeIrpfResult(gross, inssCents, deductions, irpfTable)
	irpfCents, _ := parseCents(fn, "irpf", irpfRes.Tax)
	fgtsRes := computeFgts(gross, ratePct)
	netCents := new(big.Int).Sub(gross, inssCents)
	netCents.Sub(netCents, irpfCents)
	return SalaryResult{
		GrossSalary: formatCents(gross),
		Inss:        formatCents(inssCents),
		Irpf:        irpfRes.Tax,
		NetSalary:   formatCents(netCents),
		Fgts:        fgtsRes.Deposit,
	}, nil
}

func parseFgtsRate(fn, field string, raw *string) (int64, error) {
	category := categoryStandard
	if raw != nil {
		category = *raw
	}
	if category != categoryStandard && category != categoryApprentice {
		return 0, norm.Fail(
			brasilinterface.KindInvalidArgument, fn, field, ruleR6,
			field+" must be 'standard' or 'apprentice'",
		)
	}
	if category == categoryApprentice {
		return 2, nil
	}
	return 8, nil
}

func computeFgts(gross *big.Int, ratePct int64) FgtsResult {
	deposit := new(big.Int).Mul(gross, big.NewInt(ratePct))
	deposit.Quo(deposit, big100)
	return FgtsResult{
		Deposit: formatCents(deposit),
		Rate:    formatCents(big.NewInt(ratePct * 100)),
		Act:     fgtsAct,
	}
}
