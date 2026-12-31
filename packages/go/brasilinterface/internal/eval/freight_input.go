package eval

import (
	"errors"
	"maps"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/freight"
)

const fieldDate = "date"

var freightFields = []string{"axles", "cargo", fieldDate, "distanceKm", "emptyReturnKm", "table"}

// argFreightInput reads a trip. A missing field or one of the wrong type becomes the zero value, which
// freight.Calculate refuses with the rule of that field.
func argFreightInput(a []any, i int) (*freight.Input, error) {
	if i >= len(a) {
		return nil, errors.New("missing argument")
	}
	rec, ok := a[i].(map[string]any)
	if !ok {
		return nil, invalidArgError{field: fieldFields, rule: "freight.R1", message: msgFieldsNotObject}
	}
	for _, key := range slices.Sorted(maps.Keys(rec)) {
		if !slices.Contains(freightFields, key) {
			return nil, invalidArgError{field: key, rule: ruleUnknownOption, message: msgUnknownField}
		}
	}
	return freightInput(rec), nil
}

func freightInput(rec map[string]any) *freight.Input {
	in := &freight.Input{}
	for name, field := range map[string]*string{
		"table": &in.Table, "cargo": &in.Cargo, "distanceKm": &in.DistanceKm, fieldDate: &in.Date,
	} {
		*field = textOrEmpty(rec[name])
	}
	if axles, ok := asInt64(rec["axles"]); ok {
		in.Axles = axles
	}
	if raw := rec["emptyReturnKm"]; raw != nil {
		empty := textOrEmpty(raw)
		in.EmptyReturnKm = &empty
	}
	return in
}

func textOrEmpty(raw any) string {
	v, ok := raw.(string)
	if !ok {
		return ""
	}
	return v
}
