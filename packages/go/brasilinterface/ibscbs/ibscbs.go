// Package ibscbs computes regular-regime CBS and IBS effective rates and tax amounts in cents with HALF_EVEN
// rounding per LC 214/2025 (ibsCbs.R1-ibsCbs.R3, DEC-452).
package ibscbs

import (
	"math/bits"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const (
	scale   = 1_000_000
	maxRate = 1_000_000
	ruleR1  = "ibsCbs.R1"
)

// Result holds the CBS and IBS (state and municipal) tax amounts in cents (ibsCbs.R3).
type Result struct {
	CbsCents      int64 `json:"cbsCents"`
	IbsUfCents    int64 `json:"ibsUfCents"`
	IbsMunCents   int64 `json:"ibsMunCents"`
	IbsTotalCents int64 `json:"ibsTotalCents"`
	TotalCents    int64 `json:"totalCents"`
}

func isValidRate(v int64) bool {
	return v >= 0 && v <= maxRate
}

// mulDivHalfEven computes roundHalfEven(a * b, 1_000_000) for a >= 0 and 0 <= b <= 1_000_000.
// Because b <= scale, hi < scale and the rounded quotient is always in 0..a.
func mulDivHalfEven(a, b int64) int64 {
	hi, lo := bits.Mul64(uint64(a), uint64(b))
	q, r := bits.Div64(hi, lo, scale)
	twice := r * 2
	if twice > scale || (twice == scale && q%2 != 0) {
		q++
	}
	return int64(q)
}

// EffectiveRate computes the effective rate after reduction in 1/10000 of a percent with HALF_EVEN rounding
// (ibsCbs.R1, ibsCbs.R2).
func EffectiveRate(nominalRate, reductionRate int64) (int64, error) {
	if !isValidRate(nominalRate) || !isValidRate(reductionRate) {
		return 0, norm.Fail(
			brasilinterface.KindInvalidInput,
			"ibsCbs.effectiveRate",
			"",
			ruleR1,
			"rates must be integers between 0 and 1000000",
		)
	}
	return mulDivHalfEven(nominalRate, maxRate-reductionRate), nil
}

// Calculate computes regular-regime CBS and IBS (state and municipal) amounts in cents with HALF_EVEN rounding
// (ibsCbs.R1-ibsCbs.R3).
func Calculate(baseCents, cbsRate, ibsUfRate, ibsMunRate, reductionRate int64) (Result, error) {
	if baseCents < 0 ||
		!isValidRate(cbsRate) ||
		!isValidRate(ibsUfRate) ||
		!isValidRate(ibsMunRate) ||
		!isValidRate(reductionRate) {
		return Result{}, norm.Fail(
			brasilinterface.KindInvalidInput,
			"ibsCbs.calculate",
			"",
			ruleR1,
			"baseCents must be >= 0 and rates must be integers between 0 and 1000000",
		)
	}

	factor := maxRate - reductionRate
	cbsEff := mulDivHalfEven(cbsRate, factor)
	ibsUfEff := mulDivHalfEven(ibsUfRate, factor)
	ibsMunEff := mulDivHalfEven(ibsMunRate, factor)

	cbsCents := mulDivHalfEven(baseCents, cbsEff)
	ibsUfCents := mulDivHalfEven(baseCents, ibsUfEff)
	ibsMunCents := mulDivHalfEven(baseCents, ibsMunEff)
	ibsTotalCents := ibsUfCents + ibsMunCents
	totalCents := cbsCents + ibsTotalCents

	return Result{
		CbsCents:      cbsCents,
		IbsUfCents:    ibsUfCents,
		IbsMunCents:   ibsMunCents,
		IbsTotalCents: ibsTotalCents,
		TotalCents:    totalCents,
	}, nil
}
