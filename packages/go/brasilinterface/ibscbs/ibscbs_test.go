package ibscbs_test

import (
	"errors"
	"math"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/ibscbs"
)

func TestEffectiveRate(t *testing.T) {
	t.Parallel()
	cases := []struct {
		nominal   int64
		reduction int64
		want      int64
	}{
		{9_000, 0, 9_000},
		{9_000, 600_000, 3_600},
		{3, 500_000, 2},
		{5, 500_000, 2},
		{1_000_000, 0, 1_000_000},
		{1_000_000, 1_000_000, 0},
		{0, 500_000, 0},
		{3, 333_333, 2},
		{2, 333_333, 1},
	}
	for _, tc := range cases {
		got, err := ibscbs.EffectiveRate(tc.nominal, tc.reduction)
		if err != nil {
			t.Fatalf("EffectiveRate(%d, %d) unexpected error: %v", tc.nominal, tc.reduction, err)
		}
		if got != tc.want {
			t.Errorf("EffectiveRate(%d, %d) = %d, want %d", tc.nominal, tc.reduction, got, tc.want)
		}
	}
}

func TestEffectiveRateInvalid(t *testing.T) {
	t.Parallel()
	for _, tc := range [][2]int64{
		{-1, 0},
		{0, -1},
		{1_000_001, 0},
		{0, 1_000_001},
		{math.MinInt64, 0},
		{0, math.MaxInt64},
	} {
		_, err := ibscbs.EffectiveRate(tc[0], tc[1])
		var lib *brasilinterface.Error
		if !errors.As(err, &lib) || lib.Kind != brasilinterface.KindInvalidInput || lib.Rule != "ibsCbs.R1" {
			t.Errorf("EffectiveRate(%d, %d) err = %v, want invalid_input ibsCbs.R1", tc[0], tc[1], err)
		}
	}
}

func TestCalculate(t *testing.T) {
	t.Parallel()
	got, err := ibscbs.Calculate(100_000, 9_000, 1_000, 0, 0)
	want := ibscbs.Result{CbsCents: 900, IbsUfCents: 100, IbsMunCents: 0, IbsTotalCents: 100, TotalCents: 1_000}
	if err != nil || got != want {
		t.Fatalf("Calculate case 1 = (%+v, %v), want (%+v, nil)", got, err, want)
	}

	got, err = ibscbs.Calculate(100_000, 88_000, 110_000, 67_000, 600_000)
	want = ibscbs.Result{CbsCents: 3_520, IbsUfCents: 4_400, IbsMunCents: 2_680, IbsTotalCents: 7_080, TotalCents: 10_600}
	if err != nil || got != want {
		t.Fatalf("Calculate case 2 = (%+v, %v), want (%+v, nil)", got, err, want)
	}

	got, err = ibscbs.Calculate(math.MaxInt64/4, 1_000_000, 1_000_000, 0, 0)
	want = ibscbs.Result{
		CbsCents:      math.MaxInt64 / 4,
		IbsUfCents:    math.MaxInt64 / 4,
		IbsMunCents:   0,
		IbsTotalCents: math.MaxInt64 / 4,
		TotalCents:    (math.MaxInt64 / 4) * 2,
	}
	if err != nil || got != want {
		t.Fatalf("Calculate large base = (%+v, %v), want (%+v, nil)", got, err, want)
	}
}

func TestCalculateInvalid(t *testing.T) {
	t.Parallel()
	for _, tc := range [][5]int64{
		{-1, 9_000, 1_000, 0, 0},
		{100, -1, 0, 0, 0},
		{100, 1_000_001, 0, 0, 0},
		{100, 0, -1, 0, 0},
		{100, 0, 1_000_001, 0, 0},
		{100, 0, 0, -1, 0},
		{100, 0, 0, 1_000_001, 0},
		{100, 0, 0, 0, -1},
		{100, 0, 0, 0, 1_000_001},
	} {
		_, err := ibscbs.Calculate(tc[0], tc[1], tc[2], tc[3], tc[4])
		var lib *brasilinterface.Error
		if !errors.As(err, &lib) || lib.Kind != brasilinterface.KindInvalidInput || lib.Rule != "ibsCbs.R1" {
			t.Errorf("Calculate(%v) err = %v, want invalid_input ibsCbs.R1", tc, err)
		}
	}
}
