// Package ibscbs computes regular-regime CBS and IBS effective rates and tax amounts in cents with HALF_EVEN
// rounding per LC 214/2025 (ibsCbs.R1-ibsCbs.R3, DEC-452).
package ibscbs

import (
	"math/big"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const (
	scale   = 1_000_000
	maxRate = 1_000_000
	ruleR1  = "ibsCbs.R1"
)

// Input holds the fields for Calculate (ibsCbs.R1-ibsCbs.R3).
type Input struct {
	BaseCents     int64 `json:"baseCents"`
	CbsRate       int64 `json:"cbsRate"`
	IbsUfRate     int64 `json:"ibsUfRate"`
	IbsMunRate    int64 `json:"ibsMunRate"`
	ReductionRate int64 `json:"reductionRate"`
}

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
func mulDivHalfEven(a, b int64) int64 {
	prod := new(big.Int).Mul(big.NewInt(a), big.NewInt(b))
	q, r := new(big.Int).QuoRem(prod, big.NewInt(scale), new(big.Int))
	twice := r.Int64() * 2
	qv := q.Int64()
	if twice > scale || (twice == scale && qv%2 != 0) {
		qv++
	}
	return qv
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
func Calculate(in Input) (Result, error) {
	if in.BaseCents < 0 ||
		!isValidRate(in.CbsRate) ||
		!isValidRate(in.IbsUfRate) ||
		!isValidRate(in.IbsMunRate) ||
		!isValidRate(in.ReductionRate) {
		return Result{}, norm.Fail(
			brasilinterface.KindInvalidInput,
			"ibsCbs.calculate",
			"",
			ruleR1,
			"baseCents must be >= 0 and rates must be integers between 0 and 1000000",
		)
	}

	factor := maxRate - in.ReductionRate
	cbsEff := mulDivHalfEven(in.CbsRate, factor)
	ibsUfEff := mulDivHalfEven(in.IbsUfRate, factor)
	ibsMunEff := mulDivHalfEven(in.IbsMunRate, factor)

	cbsCents := mulDivHalfEven(in.BaseCents, cbsEff)
	ibsUfCents := mulDivHalfEven(in.BaseCents, ibsUfEff)
	ibsMunCents := mulDivHalfEven(in.BaseCents, ibsMunEff)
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
