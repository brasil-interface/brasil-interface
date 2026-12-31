package eval

import (
	"errors"
	"maps"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nfsedps"
)

const (
	ruleNfseDpsField = "nfseDps.R3"
	fieldSeries      = "series"
	fieldNumber      = "number"
)

var nfseDpsFields = []string{"municipalityCode", "inscType", "insc", fieldSeries, fieldNumber}

func argNfseDpsIdInput(a []any, i int) (*nfsedps.IdInput, error) {
	if i >= len(a) {
		return nil, errors.New("missing argument")
	}
	rec, ok := a[i].(map[string]any)
	if !ok {
		return nil, invalidArgError{
			field: fieldFields, rule: ruleNfseDpsField, message: msgFieldsNotObject,
		}
	}
	for _, key := range slices.Sorted(maps.Keys(rec)) {
		if !slices.Contains(nfseDpsFields, key) {
			return nil, invalidArgError{field: key, rule: ruleUnknownOption, message: msgUnknownField}
		}
	}
	vals, err := readNfseDpsFields(rec)
	if err != nil {
		return nil, err
	}
	return &nfsedps.IdInput{
		MunicipalityCode: vals[0],
		InscType:         vals[1],
		Insc:             vals[2],
		Series:           vals[3],
		Number:           vals[4],
	}, nil
}

func readNfseDpsFields(rec map[string]any) ([]string, error) {
	vals := make([]string, len(nfseDpsFields))
	for k, name := range nfseDpsFields {
		raw, present := rec[name]
		if !present {
			return nil, invalidArgError{field: name, rule: ruleNfseDpsField, message: "missing " + name}
		}
		s, isStr := raw.(string)
		if !isStr {
			return nil, invalidArgError{field: name, rule: ruleNfseDpsField, message: "bad " + name}
		}
		vals[k] = s
	}
	return vals, nil
}
