package eval

import (
	"encoding/json"
	"errors"
	"maps"
	"math"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/ibscbs"
)

var ibsCbsFields = []string{"baseCents", "cbsRate", "ibsUfRate", "ibsMunRate", "reductionRate"}

const ruleIbsCbsField = "ibsCbs.R1"

func argIbsCbsInput(a []any, i int) (ibscbs.Input, error) {
	if i >= len(a) {
		return ibscbs.Input{}, errors.New("missing argument")
	}
	rec, ok := a[i].(map[string]any)
	if !ok {
		return ibscbs.Input{}, invalidArgError{
			field:   fieldFields,
			rule:    ruleIbsCbsField,
			message: "fields is not an object",
		}
	}
	for _, key := range slices.Sorted(maps.Keys(rec)) {
		if !slices.Contains(ibsCbsFields, key) {
			return ibscbs.Input{}, invalidArgError{field: key, rule: ruleUnknownOption, message: "unknown field"}
		}
	}
	vals, err := readIbsCbsInts(rec)
	if err != nil {
		return ibscbs.Input{}, err
	}
	return ibscbs.Input{
		BaseCents:     vals[0],
		CbsRate:       vals[1],
		IbsUfRate:     vals[2],
		IbsMunRate:    vals[3],
		ReductionRate: vals[4],
	}, nil
}

func readIbsCbsInts(rec map[string]any) ([]int64, error) {
	vals := make([]int64, len(ibsCbsFields))
	for k, name := range ibsCbsFields {
		raw, present := rec[name]
		if !present {
			return nil, invalidArgError{field: name, rule: ruleIbsCbsField, message: "missing " + name}
		}
		v, ok := asInt64(raw)
		if !ok {
			return nil, invalidArgError{field: name, rule: ruleIbsCbsField, message: "bad " + name}
		}
		vals[k] = v
	}
	return vals, nil
}

func asInt64(raw any) (int64, bool) {
	switch v := raw.(type) {
	case json.Number:
		n, err := v.Int64()
		return n, err == nil
	case float64:
		if math.IsNaN(v) || math.IsInf(v, 0) || v != math.Trunc(v) {
			return 0, false
		}
		if v >= math.MaxInt64 || v < math.MinInt64 {
			return 0, false
		}
		return int64(v), true
	default:
		return 0, false
	}
}
