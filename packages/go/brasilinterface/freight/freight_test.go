package freight_test

import (
	"errors"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/freight"
)

const (
	ruleDistance = "freight.R2"
	ruleTable    = "freight.R5"
)

func trip(change func(*freight.Input)) *freight.Input {
	in := &freight.Input{Date: "2026-10-15", Table: "A", Cargo: "granel_solido", Axles: 7, DistanceKm: "300"}
	change(in)
	return in
}

func text(v string) *string { return &v }

func TestCalculate(t *testing.T) {
	t.Parallel()
	got, err := freight.Calculate(trip(func(*freight.Input) {}))
	want := freight.Result{
		Floor: "3289.82", Ccd: "8.2316", Cc: "820.34", Axles: 7,
		Act: "Portaria SUROC nº 22/2026", ValidFrom: "2026-09-30", ValidUntil: "2027-01-20",
	}
	if err != nil || got != want {
		t.Errorf("Calculate = %+v, %v, want %+v", got, err, want)
	}
}

func TestCalculateFloor(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		name   string
		change func(*freight.Input)
		floor  string
		axles  int64
	}{
		{"empty return (R6)", func(in *freight.Input) { in.EmptyReturnKm = text("300") }, "5561.74", 7},
		{"tie goes up (R7)", func(in *freight.Input) { in.Axles, in.DistanceKm = 3, "30" }, "709.91", 3},
		{"8 axles use 7 (R4)", func(in *freight.Input) { in.Axles = 8 }, "3289.82", 7},
		{"12 axles use 9 (R4)", func(in *freight.Input) { in.Axles = 12 }, "3738.45", 9},
		{"blank uses higher (R4)", func(in *freight.Input) { in.Table, in.Axles = "B", 3 }, "2139.54", 4},
		{"blank uses lower (R4)", func(in *freight.Input) { in.Cargo = "carga_granel_pressurizada" }, "3168.38", 6},
	} {
		got, err := freight.Calculate(trip(c.change))
		if err != nil || got.Floor != c.floor || got.Axles != c.axles {
			t.Errorf("%s: %+v, %v, want %s with %d axles", c.name, got, err, c.floor, c.axles)
		}
	}
}

func TestCalculateErrors(t *testing.T) {
	t.Parallel()
	argument := brasilinterface.KindInvalidArgument
	for _, c := range []struct {
		in    *freight.Input
		kind  brasilinterface.Kind
		rule  string
		field string
	}{
		{nil, argument, "freight.R1", "fields"},
		{trip(func(in *freight.Input) { in.Date = "2026-02-30" }), brasilinterface.KindInvalidInput, "freight.R1", ""},
		{trip(func(in *freight.Input) { in.DistanceKm = "0" }), argument, ruleDistance, "distanceKm"},
		{trip(func(in *freight.Input) { in.DistanceKm = "1e2" }), argument, ruleDistance, "distanceKm"},
		{trip(func(in *freight.Input) { in.EmptyReturnKm = text("-1") }), argument, ruleDistance, "emptyReturnKm"},
		{trip(func(in *freight.Input) { in.Date = "2026-09-29" }), brasilinterface.KindOutOfRange, "freight.R3", ""},
		{trip(func(in *freight.Input) { in.Date = "2027-01-21" }), brasilinterface.KindOutOfRange, "freight.R3", ""},
		{trip(func(in *freight.Input) { in.Axles = 1 }), argument, "freight.R4", "axles"},
		{trip(func(in *freight.Input) { in.Table = "E" }), argument, ruleTable, "table"},
		{trip(func(in *freight.Input) { in.Cargo = "madeira" }), argument, ruleTable, "cargo"},
	} {
		_, err := freight.Calculate(c.in)
		var e *brasilinterface.Error
		if !errors.As(err, &e) || e.Kind != c.kind || e.Rule != c.rule || e.Field != c.field {
			t.Errorf("Calculate(%+v) error = %v, want %s %s %q", c.in, err, c.kind, c.rule, c.field)
		}
	}
}
