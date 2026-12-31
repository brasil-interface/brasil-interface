package payroll_test

import (
	"errors"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/payroll"
)

const (
	testMonth        = "2026-06"
	testBadMonth     = "2026-13"
	testMissingMonth = "2027-01"
	testNegAmount    = "-1.00"
	testZero         = "0.00"
	testMinWage      = "1621.00"
	test5000         = "5000.00"
	test6000         = "6000.00"
	testInss6k       = "641.50"
	testCeiling      = "8475.55"
	testInssAct      = "Portaria Interministerial MPS/MF nº 13/2026"
	testIrpfAct      = "Lei nº 15.191/2025; Lei nº 15.270/2025"
)

func strPtr(s string) *string { return &s }
func intPtr(n int64) *int64   { return &n }

func assertErrDetail(t *testing.T, err error, kind brasilinterface.Kind, fn, rule, field string) {
	t.Helper()
	var lib *brasilinterface.Error
	if !errors.As(err, &lib) {
		t.Fatalf("got error %v, want *brasilinterface.Error(%s, %s, %s, %s)", err, kind, fn, rule, field)
	}
	if lib.Kind != kind || lib.Function != fn || lib.Rule != rule || lib.Field != field {
		t.Fatalf(
			"got (%s, %s, %s, %s), want (%s, %s, %s, %s)",
			lib.Kind, lib.Function, lib.Rule, lib.Field, kind, fn, rule, field,
		)
	}
}

func assertErrKind(t *testing.T, err error, kind brasilinterface.Kind, rule, field string) {
	t.Helper()
	var lib *brasilinterface.Error
	if !errors.As(err, &lib) {
		t.Fatalf("got error %v, want *brasilinterface.Error(%s, %s, %s)", err, kind, rule, field)
	}
	if lib.Kind != kind || lib.Rule != rule || lib.Field != field {
		t.Fatalf("got (%s, %s, %s), want (%s, %s, %s)", lib.Kind, lib.Rule, lib.Field, kind, rule, field)
	}
}

func inssWant(contribution, base, rate string) payroll.InssResult {
	return payroll.InssResult{
		Contribution:     contribution,
		ContributionBase: base,
		Ceiling:          testCeiling,
		EffectiveRate:    rate,
		Act:              testInssAct,
	}
}

func TestCalculateInss(t *testing.T) {
	t.Parallel()
	tests := []struct {
		name string
		in   payroll.InssInput
		want payroll.InssResult
	}{
		{
			"zero salary",
			payroll.InssInput{GrossSalary: testZero, Month: testMonth},
			inssWant(testZero, testZero, testZero),
		},
		{
			"minimum wage",
			payroll.InssInput{GrossSalary: testMinWage, Month: "2026-01"},
			inssWant("121.57", testMinWage, "7.50"),
		},
		{
			"integer input",
			payroll.InssInput{GrossSalary: "1621", Month: "2026-01"},
			inssWant("121.57", testMinWage, "7.50"),
		},
		{
			"mid salary",
			payroll.InssInput{GrossSalary: test6000, Month: testMonth},
			inssWant(testInss6k, test6000, "10.69"),
		},
		{
			"above ceiling",
			payroll.InssInput{GrossSalary: "10000.00", Month: "2026-12"},
			inssWant("988.07", testCeiling, "9.88"),
		},
	}
	for _, tc := range tests {
		got, err := payroll.CalculateInss(tc.in)
		if err != nil {
			t.Fatalf("%s: unexpected error %v", tc.name, err)
		}
		if got != tc.want {
			t.Errorf("%s: got %+v, want %+v", tc.name, got, tc.want)
		}
	}
}

func TestCalculateInssErrors(t *testing.T) {
	t.Parallel()
	_, err := payroll.CalculateInss(payroll.InssInput{GrossSalary: testNegAmount, Month: testMonth})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R1", "grossSalary")

	_, err = payroll.CalculateInss(payroll.InssInput{GrossSalary: "1000.005", Month: testMonth})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R1", "grossSalary")

	_, err = payroll.CalculateInss(payroll.InssInput{GrossSalary: "1000000000000000.00", Month: testMonth})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R1", "grossSalary")

	_, err = payroll.CalculateInss(payroll.InssInput{GrossSalary: test5000, Month: testBadMonth})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R2", "month")

	_, err = payroll.CalculateInss(payroll.InssInput{GrossSalary: test5000, Month: testMissingMonth})
	assertErrKind(t, err, brasilinterface.KindOutOfRange, "payroll.R3", "")
}

func TestCalculateIrpf(t *testing.T) {
	t.Parallel()
	got, err := payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: test5000, Month: testMonth})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := payroll.IrpfResult{
		Tax:                testZero,
		TaxBeforeReduction: "312.89",
		Reduction:          "312.89",
		TaxableBase:        "4392.80",
		DeductionUsed:      "607.20",
		UsedSimplified:     true,
		Act:                testIrpfAct,
	}
	if got != want {
		t.Errorf("5000: got %+v, want %+v", got, want)
	}

	got, err = payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: test6000, Month: testMonth})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want = payroll.IrpfResult{
		Tax:                "385.11",
		TaxBeforeReduction: "564.86",
		Reduction:          "179.75",
		TaxableBase:        "5358.50",
		DeductionUsed:      testInss6k,
		UsedSimplified:     false,
		Act:                testIrpfAct,
	}
	if got != want {
		t.Errorf("6000: got %+v, want %+v", got, want)
	}

	got, err = payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: "10000.00", Month: testMonth})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want = payroll.IrpfResult{
		Tax:                "1569.55",
		TaxBeforeReduction: "1569.55",
		Reduction:          testZero,
		TaxableBase:        "9011.93",
		DeductionUsed:      "988.07",
		UsedSimplified:     false,
		Act:                testIrpfAct,
	}
	if got != want {
		t.Errorf("10000: got %+v, want %+v", got, want)
	}
}

func TestCalculateIrpfDeductionsAndMaxSalary(t *testing.T) {
	t.Parallel()
	// With 2 dependents (379.18) + alimony (200.00) + other (100.00) + explicit INSS (100.00) = 779.18 > 607.20.
	got, err := payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary:     test5000,
		Month:           testMonth,
		Inss:            strPtr("100.00"),
		Dependents:      intPtr(2),
		Alimony:         strPtr("200.00"),
		OtherDeductions: strPtr("100.00"),
	})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if got.UsedSimplified || got.DeductionUsed != "779.18" || got.TaxableBase != "4220.82" {
		t.Errorf("deductions: got %+v", got)
	}

	// Ensure 15-digit gross salary does not overflow int64.
	_, err = payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary: "999999999999999.99",
		Month:       testMonth,
		Inss:        strPtr("988.07"),
	})
	if err != nil {
		t.Fatalf("max salary unexpected error: %v", err)
	}

	// Lei 15.270/2025 linear reduction rounds the product half-up, then subtracts:
	// 0.133145 * 7000.00 = 932.015 -> 932.02, and 978.62 - 932.02 = 46.60.
	got, err = payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: "7000.00", Month: testMonth})
	if err != nil {
		t.Fatalf("7000 unexpected error: %v", err)
	}
	if got.Reduction != "46.60" {
		t.Errorf("7000 reduction: got %s, want 46.60", got.Reduction)
	}
}

func TestCalculateIrpfValidationOrder(t *testing.T) {
	t.Parallel()
	// Deductions are validated before looking up official tables (even for an unsupported month).
	const irpfFn = "payroll.calculateIrpf"
	_, err := payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary: test5000,
		Month:       testMissingMonth,
		Dependents:  intPtr(-1),
	})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, irpfFn, "payroll.R5", "dependents")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary: test5000,
		Month:       testMissingMonth,
		Alimony:     strPtr("-1"),
	})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, irpfFn, "payroll.R1", "alimony")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary:     test5000,
		Month:           testMissingMonth,
		OtherDeductions: strPtr("-1"),
	})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, irpfFn, "payroll.R1", "otherDeductions")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary: test5000,
		Month:       testMissingMonth,
		Inss:        strPtr("500.00"),
	})
	assertErrKind(t, err, brasilinterface.KindOutOfRange, "payroll.R3", "")
}

func TestCalculateFgts(t *testing.T) {
	t.Parallel()
	got, err := payroll.CalculateFgts(payroll.FgtsInput{GrossSalary: test6000})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := payroll.FgtsResult{Deposit: "480.00", Rate: "8.00", Act: "Lei nº 8.036/1990, art. 15"}
	if got != want {
		t.Errorf("standard: got %+v, want %+v", got, want)
	}

	got, err = payroll.CalculateFgts(payroll.FgtsInput{GrossSalary: testMinWage, Category: strPtr("apprentice")})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want = payroll.FgtsResult{Deposit: "32.42", Rate: "2.00", Act: "Lei nº 8.036/1990, art. 15"}
	if got != want {
		t.Errorf("apprentice: got %+v, want %+v", got, want)
	}

	_, err = payroll.CalculateFgts(payroll.FgtsInput{GrossSalary: testNegAmount})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R1", "grossSalary")

	_, err = payroll.CalculateFgts(payroll.FgtsInput{GrossSalary: testMinWage, Category: strPtr("unknown")})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R6", "category")
}

func TestCalculateSalary(t *testing.T) {
	t.Parallel()
	got, err := payroll.CalculateSalary(payroll.SalaryInput{GrossSalary: test6000, Month: testMonth})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	want := payroll.SalaryResult{
		GrossSalary: test6000,
		Inss:        testInss6k,
		Irpf:        "385.11",
		NetSalary:   "4973.39",
		Fgts:        "480.00",
	}
	if got != want {
		t.Errorf("got %+v, want %+v", got, want)
	}

	const salaryFn = "payroll.calculateSalary"
	_, err = payroll.CalculateSalary(payroll.SalaryInput{GrossSalary: testNegAmount, Month: testMonth})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, salaryFn, "payroll.R1", "grossSalary")

	_, err = payroll.CalculateSalary(payroll.SalaryInput{GrossSalary: test6000, Month: testBadMonth})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, salaryFn, "payroll.R2", "month")

	_, err = payroll.CalculateSalary(payroll.SalaryInput{GrossSalary: test6000, Month: testMissingMonth})
	assertErrDetail(t, err, brasilinterface.KindOutOfRange, salaryFn, "payroll.R3", "")

	_, err = payroll.CalculateSalary(payroll.SalaryInput{
		GrossSalary: test6000, Month: testMonth, Dependents: intPtr(-1),
	})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, salaryFn, "payroll.R5", "dependents")

	_, err = payroll.CalculateSalary(payroll.SalaryInput{
		GrossSalary: test6000, Month: testMonth, FgtsCategory: strPtr("unknown"),
	})
	assertErrDetail(t, err, brasilinterface.KindInvalidArgument, salaryFn, "payroll.R6", "fgtsCategory")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: testNegAmount, Month: testMonth})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R1", "grossSalary")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: test6000, Month: testBadMonth})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R2", "month")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{
		GrossSalary: test6000, Month: testMonth, Inss: strPtr(testNegAmount),
	})
	assertErrKind(t, err, brasilinterface.KindInvalidArgument, "payroll.R1", "inss")

	_, err = payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: test6000, Month: testMissingMonth})
	assertErrKind(t, err, brasilinterface.KindOutOfRange, "payroll.R3", "")

	gotIrpf, err := payroll.CalculateIrpf(payroll.IrpfInput{GrossSalary: testMinWage, Month: testMonth})
	if err != nil || gotIrpf.Tax != testZero {
		t.Fatalf("exempt IRPF: got (%+v, %v), want tax 0.00", gotIrpf, err)
	}
}
