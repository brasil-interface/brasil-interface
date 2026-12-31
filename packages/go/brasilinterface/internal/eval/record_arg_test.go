package eval_test

import (
	"maps"
	"testing"
)

// TestPixRecordNamesTheFirstField checks the record of pixCode.build: a record that is not an object, a missing
// required field, and a field that is null or not text break R34 on the first such field. A library rule on an
// earlier field wins over it.
func TestPixRecordNamesTheFirstField(t *testing.T) {
	t.Parallel()
	base := map[string]any{pixKeyField: "123456789", nameKey: "Fulano", cityKey: brasilia}
	with := func(k string, v any) map[string]any {
		r := map[string]any{}
		maps.Copy(r, base)
		r[k] = v
		return r
	}
	without := func(k string) map[string]any {
		r := map[string]any{}
		maps.Copy(r, base)
		delete(r, k)
		return r
	}
	for _, c := range []struct {
		name, field, rule string
		record            any
	}{
		{"not an object", "fields", pixR34, "x"},
		{"missing key", pixKeyField, pixR34, without(pixKeyField)},
		{"null name", nameKey, pixR34, with(nameKey, nil)},
		{"number key", pixKeyField, pixR34, with(pixKeyField, 1)},
		{"number amount", "amount", pixR34, with("amount", 5)},
		{"library rule on an earlier field wins", pixKeyField, "pixCode.R33", map[string]any{
			pixKeyField: "a b", nameKey: 5, cityKey: brasilia,
		}},
		{"library rule on a later field loses", nameKey, pixR34, with(nameKey, 5)},
		{"bad key before a missing name", pixKeyField, "pixCode.R33", map[string]any{pixKeyField: "a b"}},
		{"a key in the wrong case is undeclared", "pixkey", "C-OPT-1", map[string]any{
			"pixkey": base[pixKeyField], nameKey: base[nameKey], cityKey: base[cityKey],
		}},
	} {
		got := serve(t, map[string]any{"fn": pixBuild, argsKey: []any{c.record}})
		e := errorOf(got)
		if e["kind"] != invalidArgument || e["field"] != c.field || e["rule"] != c.rule {
			t.Errorf("%s: gave %v, want invalid_argument %s on %s", c.name, got, c.rule, c.field)
		}
	}
	for _, r := range []map[string]any{base, with("amount", nil)} {
		if got := serve(t, map[string]any{"fn": pixBuild, argsKey: []any{r}}); got["error"] != nil {
			t.Errorf("%v gave %v, want no error: an optional field not given", r, got)
		}
	}
}

// TestWholeNumbersSaturateAndUFMustBeText sends a whole number past the int range, and a UF that is not text: a
// crash is not an answer, and the UF is C-NORM-9.
func TestWholeNumbersSaturateAndUFMustBeText(t *testing.T) {
	t.Parallel()
	if got := serve(t, map[string]any{"fn": "date.getHolidays", argsKey: []any{-1e20}}); crashed(got) {
		t.Fatalf("a whole number past the int range crashed: %v", got)
	}
	got := serve(t, map[string]any{"fn": "rg.format", argsKey: []any{"17286809725", 5}})
	e := errorOf(got)
	if e["kind"] != invalidArgument || e["field"] != "uf" || e["rule"] != ruleUF {
		t.Fatalf("gave %v, want invalid_argument C-NORM-9 on uf", got)
	}
}

// grossKey is the gross salary field of termination and payroll records.
const grossKey = "grossSalary"

// TestARecordWholeNumberSaturates sends a whole number past the int range in a record: no crash, and a negative one
// breaks the rule of its field.
func TestARecordWholeNumberSaturates(t *testing.T) {
	t.Parallel()
	const field = "expiredVacationPeriods"
	record := func(periods float64) map[string]any {
		return serve(t, map[string]any{"fn": "termination.calculate", argsKey: []any{map[string]any{
			grossKey: "3000.00", "admissionDate": "2024-01-15", "terminationDate": "2026-06-15",
			"terminationType": "resignation", "noticeMode": "worked", "fgtsBalance": "0.00", field: periods,
		}}})
	}
	if got := record(1e20); crashed(got) {
		t.Fatalf("a whole number past the int range crashed: %v", got)
	}
	got := record(-1e20)
	if e := errorOf(got); e["kind"] != invalidArgument || e["field"] != field {
		t.Fatalf("gave %v, want invalid_argument on %s", got, field)
	}
}

// TestTerminationRecordArgChecksEarlierField checks that an earlier library rule wins over a non-string later field.
func TestTerminationRecordArgChecksEarlierField(t *testing.T) {
	t.Parallel()
	got := serve(t, map[string]any{
		"fn":    "termination.calculate",
		argsKey: []any{map[string]any{grossKey: "-1.00", "admissionDate": 123}},
	})
	e := errorOf(got)
	if e["kind"] != invalidArgument || e["field"] != grossKey || e["rule"] != "termination.R1" {
		t.Fatalf("gave %v, want invalid_argument termination.R1 on grossSalary", got)
	}
}

const (
	payrollMonthKey = "month"
	payrollIrpfFn   = "payroll.calculateIrpf"
	payrollDepKey   = "dependents"
)

// TestPayrollRecordArgs covers payroll recordArg check hooks.
func TestPayrollRecordArgs(t *testing.T) {
	t.Parallel()
	const badGross = "-1.00"
	for _, tc := range []struct {
		fn   string
		body map[string]any
	}{
		{"payroll.calculateInss", map[string]any{grossKey: badGross, payrollMonthKey: 123}},
		{payrollIrpfFn, map[string]any{grossKey: badGross, payrollMonthKey: 123}},
		{"payroll.calculateFgts", map[string]any{grossKey: badGross, "category": 123}},
		{"payroll.calculateSalary", map[string]any{grossKey: badGross, payrollMonthKey: 123}},
	} {
		got := serve(t, map[string]any{"fn": tc.fn, argsKey: []any{tc.body}})
		if e := errorOf(got); e["kind"] != invalidArgument {
			t.Fatalf("%s: gave %v, want invalid_argument", tc.fn, got)
		}
	}
}

// TestPayrollOptionalIntField covers optional integer validation and saturation.
func TestPayrollOptionalIntField(t *testing.T) {
	t.Parallel()
	for _, bad := range []any{"not-int", 1.5, -1e20} {
		got := serve(t, map[string]any{
			"fn":    payrollIrpfFn,
			argsKey: []any{map[string]any{grossKey: "5000.00", payrollMonthKey: "2026-06", payrollDepKey: bad}},
		})
		if e := errorOf(got); e["kind"] != invalidArgument || e["field"] != payrollDepKey {
			t.Fatalf("dependents=%v: gave %v, want invalid_argument on dependents", bad, got)
		}
	}
	got := serve(t, map[string]any{
		"fn":    payrollIrpfFn,
		argsKey: []any{map[string]any{grossKey: "5000.00", payrollMonthKey: "2026-06", payrollDepKey: 1e20}},
	})
	if got["error"] != nil {
		t.Fatalf("dependents=1e20: unexpected error %v", got)
	}
}
