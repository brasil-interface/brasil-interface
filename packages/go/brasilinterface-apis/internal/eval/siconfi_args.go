package eval

import (
	"fmt"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/siconfi"
)

const (
	notObjectMsg    = "query must be an object"
	notStringMsg    = "option is not a string"
	fieldQuery      = "query"
	fieldYear       = "year"
	fieldPeriod     = "period"
	fieldEntityCode = "entityCode"
	fieldAnnex      = "annex"
)

type queryReader struct {
	m    map[string]any
	rule string
	err  error
}

func openQuery(a []any, i int, rule string, allowed []string) queryReader {
	if i >= len(a) {
		return queryReader{rule: rule, err: fmt.Errorf("missing argument %d", i)}
	}
	m, ok := a[i].(map[string]any)
	if !ok {
		return queryReader{
			rule: rule,
			err:  invalidArgError{field: fieldQuery, rule: rule, message: notObjectMsg},
		}
	}
	for k := range m {
		if !slices.Contains(allowed, k) {
			return queryReader{rule: rule, err: invalidArgError{field: k, rule: ruleOptKeys, message: "unknown field"}}
		}
	}
	return queryReader{m: m, rule: rule}
}

func (q *queryReader) reqInt(key string) int64 {
	if q.err != nil {
		return 0
	}
	v, ok := q.m[key]
	if !ok || v == nil {
		q.err = invalidArgError{field: key, rule: q.rule, message: "missing field"}
		return 0
	}
	n, _ := argInt([]any{v}, 0)
	return n
}

func (q *queryReader) reqStr(key string) string {
	if q.err != nil {
		return ""
	}
	v, ok := q.m[key]
	if !ok || v == nil {
		q.err = invalidArgError{field: key, rule: q.rule, message: "missing field"}
		return ""
	}
	s, ok := v.(string)
	if !ok {
		q.err = invalidArgError{field: key, rule: q.rule, message: "field is not a string"}
		return ""
	}
	return s
}

func (q *queryReader) optStr(key, rule string) *string {
	if q.err != nil {
		return nil
	}
	v, ok := q.m[key]
	if !ok || v == nil {
		return nil
	}
	s, ok := v.(string)
	if !ok {
		q.err = invalidArgError{field: key, rule: rule, message: "field is not a string"}
		return nil
	}
	return &s
}

func (q *queryReader) optPage(rule string) *int64 {
	if q.err != nil {
		return nil
	}
	page, err := optPage(q.m, rule)
	q.err = err
	return page
}

func optEnum[T ~string](q *queryReader, key string, allowed []T) *T {
	s := q.optStr(key, q.rule)
	if q.err != nil || s == nil {
		return nil
	}
	v := T(*s)
	if !slices.Contains(allowed, v) {
		q.err = invalidArgError{field: key, rule: q.rule, message: "invalid " + key}
		return nil
	}
	return &v
}

var (
	validStatements    = []siconfi.StatementType{siconfi.StatementStandard, siconfi.StatementSimplified}
	validPeriodicities = []siconfi.Periodicity{siconfi.PeriodicityQuadrimestral, siconfi.PeriodicitySemestral}
)

func argRreoQuery(a []any, i int) (siconfi.RreoQuery, error) {
	keys := []string{fieldYear, fieldPeriod, fieldEntityCode, "statementType", fieldAnnex}
	q := openQuery(a, i, "siconfi.R4", keys)
	out := siconfi.RreoQuery{
		Year:          q.reqInt(fieldYear),
		Period:        q.reqInt(fieldPeriod),
		EntityCode:    q.reqInt(fieldEntityCode),
		StatementType: optEnum(&q, "statementType", validStatements),
		Annex:         q.optStr(fieldAnnex, "siconfi.R7"),
	}
	return out, q.err
}

func argRgfQuery(a []any, i int) (siconfi.RgfQuery, error) {
	keys := []string{fieldYear, fieldPeriod, fieldEntityCode, "power", "periodicity", "statementType", fieldAnnex}
	q := openQuery(a, i, "siconfi.R5", keys)
	out := siconfi.RgfQuery{
		Year:          q.reqInt(fieldYear),
		Period:        q.reqInt(fieldPeriod),
		EntityCode:    q.reqInt(fieldEntityCode),
		Power:         q.reqStr("power"),
		Periodicity:   optEnum(&q, "periodicity", validPeriodicities),
		StatementType: optEnum(&q, "statementType", validStatements),
		Annex:         q.optStr(fieldAnnex, "siconfi.R7"),
	}
	return out, q.err
}

func argDcaQuery(a []any, i int) (siconfi.DcaQuery, error) {
	keys := []string{fieldYear, fieldEntityCode, fieldAnnex}
	q := openQuery(a, i, "siconfi.R6", keys)
	out := siconfi.DcaQuery{
		Year:       q.reqInt(fieldYear),
		EntityCode: q.reqInt(fieldEntityCode),
		Annex:      q.optStr(fieldAnnex, "siconfi.R7"),
	}
	return out, q.err
}
