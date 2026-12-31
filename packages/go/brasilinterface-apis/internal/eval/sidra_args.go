package eval

import (
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/ibgesidra"
)

const (
	ruleSidraR1          = "ibgeSidra.R1"
	fieldTable           = "table"
	fieldTerritoryLevel  = "territoryLevel"
	fieldTerritory       = "territory"
	fieldVariable        = "variable"
	fieldClassifications = "classifications"
)

// argSidraQuery is argument i as the query of ibgeSidra.query.
func argSidraQuery(a []any, i int) (*ibgesidra.SidraQuery, error) {
	keys := []string{fieldTable, fieldTerritoryLevel, fieldTerritory, fieldVariable, fieldPeriod, fieldClassifications}
	q := openQuery(a, i, ruleSidraR1, keys)
	out := &ibgesidra.SidraQuery{
		Table: q.reqStr(fieldTable), TerritoryLevel: q.reqStr(fieldTerritoryLevel),
		Territory: q.reqStr(fieldTerritory), Variable: q.reqStr(fieldVariable),
		Period: q.reqStr(fieldPeriod), Classifications: sidraFilters(&q),
	}
	return out, q.err
}

// sidraFilters reads the optional list of classification filters.
func sidraFilters(q *queryReader) []ibgesidra.SidraClassificationFilter {
	raw := q.m[fieldClassifications]
	if q.err != nil || raw == nil {
		return nil
	}
	items, ok := raw.([]any)
	if !ok {
		q.err = invalidArgError{field: fieldClassifications, rule: ruleSidraR1, message: "field is not a list"}
		return nil
	}
	out := make([]ibgesidra.SidraClassificationFilter, len(items))
	for i := range items {
		out[i] = sidraFilter(q, items, i)
	}
	return out
}

// sidraFilter reads one classification filter of a list, keeping the first error in q.
func sidraFilter(q *queryReader, items []any, i int) ibgesidra.SidraClassificationFilter {
	if _, ok := items[i].(map[string]any); !ok && q.err == nil {
		q.err = invalidArgError{field: fieldClassifications, rule: ruleSidraR1, message: "entry is not an object"}
	}
	item := openQuery(items, i, ruleSidraR1, []string{"id", "categories"})
	out := ibgesidra.SidraClassificationFilter{ID: item.reqStr("id"), Categories: item.reqStr("categories")}
	if q.err == nil {
		q.err = item.err
	}
	return out
}
