package eval

import (
	"fmt"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/siconfi"
)

const notStringMsg = "option is not a string"

func queryMap(a []any, i int, rule string) (map[string]any, error) {
	if i >= len(a) {
		return nil, fmt.Errorf("missing argument %d", i)
	}
	m, ok := a[i].(map[string]any)
	if !ok {
		return nil, invalidArgError{field: "query", rule: rule, message: "query must be an object"}
	}
	return m, nil
}

func checkQueryKeys(m map[string]any, allowed []string) error {
	for k := range m {
		if !slices.Contains(allowed, k) {
			return invalidArgError{field: k, rule: "C-OPT-1", message: "unknown field"}
		}
	}
	return nil
}

func reqIntField(m map[string]any, key, rule string) (int64, error) {
	v, ok := m[key]
	if !ok || v == nil {
		return 0, invalidArgError{field: key, rule: rule, message: "missing field"}
	}
	n, err := argInt([]any{v}, 0)
	if err != nil {
		return 0, err
	}
	return n, nil
}

func reqStrField(m map[string]any, key, rule string) (string, error) {
	v, ok := m[key]
	if !ok || v == nil {
		return "", invalidArgError{field: key, rule: rule, message: "missing field"}
	}
	s, ok := v.(string)
	if !ok {
		return "", invalidArgError{field: key, rule: rule, message: "field is not a string"}
	}
	return s, nil
}

func optStrField(m map[string]any, key, rule string) (*string, error) {
	v, ok := m[key]
	if !ok || v == nil {
		return nil, nil
	}
	s, ok := v.(string)
	if !ok {
		return nil, invalidArgError{field: key, rule: rule, message: "field is not a string"}
	}
	return &s, nil
}

func optEnumField[T ~string](m map[string]any, key, rule string, allowed []T) (*T, error) {
	s, err := optStrField(m, key, rule)
	if err != nil || s == nil {
		return nil, err
	}
	v := T(*s)
	if !slices.Contains(allowed, v) {
		return nil, invalidArgError{field: key, rule: rule, message: "invalid " + key}
	}
	return &v, nil
}

func argRreoQuery(a []any, i int) (siconfi.RreoQuery, error) {
	var zero siconfi.RreoQuery
	m, err := queryMap(a, i, "siconfi.R4")
	if err != nil {
		return zero, err
	}
	if err := checkQueryKeys(m, []string{"year", "period", "entityCode", "statementType", "annex"}); err != nil {
		return zero, err
	}
	y, err := reqIntField(m, "year", "siconfi.R4")
	if err != nil {
		return zero, err
	}
	p, err := reqIntField(m, "period", "siconfi.R4")
	if err != nil {
		return zero, err
	}
	e, err := reqIntField(m, "entityCode", "siconfi.R4")
	if err != nil {
		return zero, err
	}
	stmt, err := optEnumField(m, "statementType", "siconfi.R4", []siconfi.StatementType{
		siconfi.StatementStandard, siconfi.StatementSimplified,
	})
	if err != nil {
		return zero, err
	}
	annex, err := optStrField(m, "annex", "siconfi.R7")
	if err != nil {
		return zero, err
	}
	return siconfi.RreoQuery{Year: y, Period: p, EntityCode: e, StatementType: stmt, Annex: annex}, nil
}

func argRgfQuery(a []any, i int) (siconfi.RgfQuery, error) {
	var zero siconfi.RgfQuery
	m, err := queryMap(a, i, "siconfi.R5")
	if err != nil {
		return zero, err
	}
	if err := checkQueryKeys(m, []string{
		"year", "period", "entityCode", "power", "periodicity", "statementType", "annex",
	}); err != nil {
		return zero, err
	}
	y, err := reqIntField(m, "year", "siconfi.R5")
	if err != nil {
		return zero, err
	}
	p, err := reqIntField(m, "period", "siconfi.R5")
	if err != nil {
		return zero, err
	}
	e, err := reqIntField(m, "entityCode", "siconfi.R5")
	if err != nil {
		return zero, err
	}
	pw, err := reqStrField(m, "power", "siconfi.R5")
	if err != nil {
		return zero, err
	}
	per, err := optEnumField(m, "periodicity", "siconfi.R5", []siconfi.Periodicity{
		siconfi.PeriodicityQuadrimestral, siconfi.PeriodicitySemestral,
	})
	if err != nil {
		return zero, err
	}
	stmt, err := optEnumField(m, "statementType", "siconfi.R5", []siconfi.StatementType{
		siconfi.StatementStandard, siconfi.StatementSimplified,
	})
	if err != nil {
		return zero, err
	}
	annex, err := optStrField(m, "annex", "siconfi.R7")
	if err != nil {
		return zero, err
	}
	return siconfi.RgfQuery{
		Year: y, Period: p, EntityCode: e, Power: pw, Periodicity: per, StatementType: stmt, Annex: annex,
	}, nil
}

func argDcaQuery(a []any, i int) (siconfi.DcaQuery, error) {
	var zero siconfi.DcaQuery
	m, err := queryMap(a, i, "siconfi.R6")
	if err != nil {
		return zero, err
	}
	if err := checkQueryKeys(m, []string{"year", "entityCode", "annex"}); err != nil {
		return zero, err
	}
	y, err := reqIntField(m, "year", "siconfi.R6")
	if err != nil {
		return zero, err
	}
	e, err := reqIntField(m, "entityCode", "siconfi.R6")
	if err != nil {
		return zero, err
	}
	annex, err := optStrField(m, "annex", "siconfi.R7")
	if err != nil {
		return zero, err
	}
	return siconfi.DcaQuery{Year: y, EntityCode: e, Annex: annex}, nil
}
