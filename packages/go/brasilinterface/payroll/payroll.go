// Package payroll computes monthly employee INSS contributions, withheld IRRF income tax,
// and employer FGTS deposits using dated official Brazilian tables (payroll.R1 to R7).
package payroll

import (
	"math/big"
	"regexp"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// InssInput holds the input fields for CalculateInss.
type InssInput struct {
	GrossSalary string `json:"grossSalary"`
	Month       string `json:"month"`
}

// InssResult holds the result of CalculateInss.
type InssResult struct {
	Contribution     string `json:"contribution"`
	ContributionBase string `json:"contributionBase"`
	Ceiling          string `json:"ceiling"`
	EffectiveRate    string `json:"effectiveRate"`
	Act              string `json:"act"`
}

// IrpfInput holds the input fields for CalculateIrpf. Optional fields are nil when not given.
type IrpfInput struct {
	GrossSalary     string  `json:"grossSalary"`
	Month           string  `json:"month"`
	Inss            *string `json:"inss"`
	Dependents      *int64  `json:"dependents"`
	Alimony         *string `json:"alimony"`
	OtherDeductions *string `json:"otherDeductions"`
}

// IrpfResult holds the result of CalculateIrpf.
type IrpfResult struct {
	Tax                string `json:"tax"`
	TaxBeforeReduction string `json:"taxBeforeReduction"`
	Reduction          string `json:"reduction"`
	TaxableBase        string `json:"taxableBase"`
	DeductionUsed      string `json:"deductionUsed"`
	UsedSimplified     bool   `json:"usedSimplified"`
	Act                string `json:"act"`
}

// SalaryInput/SalaryResult and FgtsInput/FgtsResult are in salary.go to stay within max-public-structs.

const (
	ruleR1 = "payroll.R1"
	ruleR2 = "payroll.R2"
	ruleR3 = "payroll.R3"
	ruleR5 = "payroll.R5"
	ruleR6 = "payroll.R6"

	fieldGross = "grossSalary"
	fieldMonth = "month"
	fieldInss  = "inss"

	categoryStandard   = "standard"
	categoryApprentice = "apprentice"
	fgtsAct            = "Lei nº 8.036/1990, art. 15"
)

type inssBracket struct {
	lo      int64
	hi      int64
	rateBps int64 // basis points * 10 (e.g. 7.5% = 750)
}

type inssTable struct {
	validFrom  string
	validUntil string
	act        string
	ceiling    int64
	brackets   []inssBracket
}

type irpfBracket struct {
	upTo    int64 // -1 means no upper bound
	rateBps int64 // basis points * 10 (e.g. 7.5% = 750, 27.5% = 2750)
	parcel  int64 // cents
}

type irpfTable struct {
	validFrom          string
	validUntil         string
	act                string
	dependentDeduction int64
	simplifiedDiscount int64
	brackets           []irpfBracket
	reductionZeroUpTo  int64
	reductionMax       int64
	reductionFadeUpTo  int64
	reductionIntercept int64
	reductionSlopeNum  int64
	reductionSlopeDen  int64
}

var inssTables = []inssTable{
	{
		validFrom:  "2026-01",
		validUntil: "2026-12",
		act:        "Portaria Interministerial MPS/MF nº 13/2026",
		ceiling:    847555,
		brackets: []inssBracket{
			{lo: 0, hi: 162100, rateBps: 750},
			{lo: 162100, hi: 290284, rateBps: 900},
			{lo: 290284, hi: 435427, rateBps: 1200},
			{lo: 435427, hi: 847555, rateBps: 1400},
		},
	},
}

var irpfTables = []irpfTable{
	{
		validFrom:          "2026-01",
		validUntil:         "2026-12",
		act:                "Lei nº 15.191/2025; Lei nº 15.270/2025",
		dependentDeduction: 18959,
		simplifiedDiscount: 60720,
		brackets: []irpfBracket{
			{upTo: 242880, rateBps: 0, parcel: 0},
			{upTo: 282665, rateBps: 750, parcel: 18216},
			{upTo: 375105, rateBps: 1500, parcel: 39416},
			{upTo: 466468, rateBps: 2250, parcel: 67549},
			{upTo: -1, rateBps: 2750, parcel: 90873},
		},
		reductionZeroUpTo:  500000,
		reductionMax:       31289,
		reductionFadeUpTo:  735000,
		reductionIntercept: 97862,
		reductionSlopeNum:  133145,
		reductionSlopeDen:  1000000,
	},
}

var (
	decimalRE = regexp.MustCompile(`^(?:0|[1-9]\d{0,14})(?:\.\d{1,2})?$`)
	monthRE   = regexp.MustCompile(`^\d{4}-(0[1-9]|1[012])$`)

	bigZero  = big.NewInt(0)
	big100   = big.NewInt(100)
	big10000 = big.NewInt(10000)
)

// CalculateInss computes the progressive employee INSS contribution for a reference month (payroll.R1 to R4).
func CalculateInss(input InssInput) (InssResult, error) {
	const fn = "payroll.calculateInss"
	gross, err := parseCents(fn, fieldGross, input.GrossSalary)
	if err != nil {
		return InssResult{}, err
	}
	if err := checkMonth(fn, input.Month); err != nil {
		return InssResult{}, err
	}
	table, err := findInssTable(fn, input.Month)
	if err != nil {
		return InssResult{}, err
	}
	contribution, base := computeInssCents(gross, table)
	effectiveRate := bigZero
	if gross.Sign() > 0 {
		num := new(big.Int).Mul(contribution, big10000)
		effectiveRate = divHalfUp(num, gross)
	}
	return InssResult{
		Contribution:     formatCents(contribution),
		ContributionBase: formatCents(base),
		Ceiling:          formatCents(big.NewInt(table.ceiling)),
		EffectiveRate:    formatCents(effectiveRate),
		Act:              table.act,
	}, nil
}

// CalculateIrpf computes monthly withheld IRRF income tax, including automatic simplified discount
// and the Lei 15.270/2025 monthly reduction (payroll.R1 to R5).
func CalculateIrpf(input IrpfInput) (IrpfResult, error) {
	return calculateIrpfFor("payroll.calculateIrpf", input)
}

func calculateIrpfFor(fn string, input IrpfInput) (IrpfResult, error) {
	gross, err := parseCents(fn, fieldGross, input.GrossSalary)
	if err != nil {
		return IrpfResult{}, err
	}
	if err := checkMonth(fn, input.Month); err != nil {
		return IrpfResult{}, err
	}
	var inssOverride *big.Int
	if input.Inss != nil {
		parsed, err := parseCents(fn, fieldInss, *input.Inss)
		if err != nil {
			return IrpfResult{}, err
		}
		inssOverride = parsed
	}
	deductions, err := parseIrpfDeductions(fn, input)
	if err != nil {
		return IrpfResult{}, err
	}
	inssCents, table, err := lookupIrpfInputs(fn, input.Month, gross, inssOverride)
	if err != nil {
		return IrpfResult{}, err
	}
	return computeIrpfResult(gross, inssCents, deductions, table), nil
}

func lookupIrpfInputs(fn, month string, gross, inssOverride *big.Int) (*big.Int, *irpfTable, error) {
	if inssOverride != nil {
		table, err := findIrpfTable(fn, month)
		return inssOverride, table, err
	}
	inssTable, err := findInssTable(fn, month)
	if err != nil {
		return nil, nil, err
	}
	inssCents, _ := computeInssCents(gross, inssTable)
	table, err := findIrpfTable(fn, month)
	return inssCents, table, err
}

type irpfDeductions struct {
	dependents *big.Int
	alimony    *big.Int
	other      *big.Int
}

func parseIrpfDeductions(fn string, input IrpfInput) (irpfDeductions, error) {
	ded := irpfDeductions{dependents: bigZero}
	if input.Dependents != nil {
		if *input.Dependents < 0 {
			return irpfDeductions{}, norm.Fail(
				brasilinterface.KindInvalidArgument, fn, "dependents", ruleR5,
				"dependents must be a non-negative integer",
			)
		}
		ded.dependents = big.NewInt(*input.Dependents)
	}
	var err error
	ded.alimony, err = parseOptionalCents(fn, "alimony", input.Alimony)
	if err != nil {
		return irpfDeductions{}, err
	}
	ded.other, err = parseOptionalCents(fn, "otherDeductions", input.OtherDeductions)
	if err != nil {
		return irpfDeductions{}, err
	}
	return ded, nil
}

func computeIrpfResult(
	gross, inssCents *big.Int,
	ded irpfDeductions,
	table *irpfTable,
) IrpfResult {
	depDed := new(big.Int).Mul(ded.dependents, big.NewInt(table.dependentDeduction))
	legalDeductions := new(big.Int).Add(inssCents, depDed)
	legalDeductions.Add(legalDeductions, ded.alimony)
	legalDeductions.Add(legalDeductions, ded.other)

	simplified := big.NewInt(table.simplifiedDiscount)
	usedSimplified := simplified.Cmp(legalDeductions) > 0
	deductionUsed := legalDeductions
	if usedSimplified {
		deductionUsed = simplified
	}
	taxableBase := big.NewInt(0)
	if gross.Cmp(deductionUsed) > 0 {
		taxableBase = new(big.Int).Sub(gross, deductionUsed)
	}

	taxBefore := computeProgressiveIrpf(taxableBase, table.brackets)
	reduction := computeIrpfReduction(gross, taxBefore, table)
	tax := new(big.Int).Sub(taxBefore, reduction)
	return IrpfResult{
		Tax:                formatCents(tax),
		TaxBeforeReduction: formatCents(taxBefore),
		Reduction:          formatCents(reduction),
		TaxableBase:        formatCents(taxableBase),
		DeductionUsed:      formatCents(deductionUsed),
		UsedSimplified:     usedSimplified,
		Act:                table.act,
	}
}

func computeProgressiveIrpf(taxableBase *big.Int, brackets []irpfBracket) *big.Int {
	var res *big.Int
	for _, b := range brackets {
		if b.upTo >= 0 && taxableBase.Cmp(big.NewInt(b.upTo)) > 0 {
			continue
		}
		num := new(big.Int).Mul(taxableBase, big.NewInt(b.rateBps))
		raw := divHalfUp(num, big10000)
		raw.Sub(raw, big.NewInt(b.parcel))
		if raw.Sign() > 0 {
			res = raw
		} else {
			res = big.NewInt(0)
		}
		break
	}
	return res
}

func computeIrpfReduction(gross, taxBefore *big.Int, table *irpfTable) *big.Int {
	if gross.Cmp(big.NewInt(table.reductionZeroUpTo)) <= 0 {
		return minBig(taxBefore, big.NewInt(table.reductionMax))
	}
	if gross.Cmp(big.NewInt(table.reductionFadeUpTo)) <= 0 {
		slopeDen := big.NewInt(table.reductionSlopeDen)
		lhs := new(big.Int).Mul(big.NewInt(table.reductionIntercept), slopeDen)
		rhs := new(big.Int).Mul(gross, big.NewInt(table.reductionSlopeNum))
		rawReduction := divHalfUp(lhs.Sub(lhs, rhs), slopeDen)
		return minBig(taxBefore, rawReduction)
	}
	return big.NewInt(0)
}

func computeInssCents(grossCents *big.Int, table *inssTable) (contribution, base *big.Int) {
	ceiling := big.NewInt(table.ceiling)
	base = minBig(grossCents, ceiling)
	total := big.NewInt(0)
	for _, b := range table.brackets {
		lo := big.NewInt(b.lo)
		if base.Cmp(lo) > 0 {
			hi := minBig(base, big.NewInt(b.hi))
			slice := new(big.Int).Sub(hi, lo)
			slice.Mul(slice, big.NewInt(b.rateBps))
			slice.Quo(slice, big10000) // truncated to 2 decimal places
			total.Add(total, slice)
		}
	}
	return total, base
}

func findInssTable(fn, month string) (*inssTable, error) {
	for i := range inssTables {
		t := &inssTables[i]
		if month >= t.validFrom && month <= t.validUntil {
			return t, nil
		}
	}
	return nil, norm.Fail(
		brasilinterface.KindOutOfRange, fn, "", ruleR3,
		"no official INSS table for month "+month,
	)
}

func findIrpfTable(fn, month string) (*irpfTable, error) {
	for i := range irpfTables {
		t := &irpfTables[i]
		if month >= t.validFrom && month <= t.validUntil {
			return t, nil
		}
	}
	return nil, norm.Fail(
		brasilinterface.KindOutOfRange, fn, "", ruleR3,
		"no official IRPF table for month "+month,
	)
}

func parseOptionalCents(fn, field string, value *string) (*big.Int, error) {
	if value == nil {
		return bigZero, nil
	}
	return parseCents(fn, field, *value)
}

func parseCents(fn, field, value string) (*big.Int, error) {
	if !decimalRE.MatchString(value) {
		return nil, norm.Fail(
			brasilinterface.KindInvalidArgument, fn, field, ruleR1,
			field+" must be a non-negative decimal with at most 2 decimal places",
		)
	}
	intPart, fracPart, _ := strings.Cut(value, ".")
	for len(fracPart) < 2 {
		fracPart += "0"
	}
	cents, _ := new(big.Int).SetString(intPart+fracPart, 10)
	return cents, nil
}

func formatCents(cents *big.Int) string {
	intPart, fracPart := new(big.Int).QuoRem(cents, big100, new(big.Int))
	frac := fracPart.String()
	if len(frac) == 1 {
		frac = "0" + frac
	}
	return intPart.String() + "." + frac
}

func divHalfUp(num, den *big.Int) *big.Int {
	half := new(big.Int).Rsh(den, 1)
	sum := new(big.Int).Add(num, half)
	return sum.Quo(sum, den)
}

func minBig(a, b *big.Int) *big.Int {
	if a.Cmp(b) < 0 {
		return a
	}
	return b
}

func checkMonth(fn, value string) error {
	if !monthRE.MatchString(value) {
		return norm.Fail(
			brasilinterface.KindInvalidArgument, fn, fieldMonth, ruleR2,
			"month must be in YYYY-MM format",
		)
	}
	return nil
}
