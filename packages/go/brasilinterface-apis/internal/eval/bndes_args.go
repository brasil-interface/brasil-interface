package eval

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/bndes"

const ruleBndesR1 = "bndes.R1"

// argDatasetSearchQuery is argument i as the query of bndes.searchDatasets.
func argDatasetSearchQuery(a []any, i int) (bndes.DatasetSearchQuery, error) {
	q := openQuery(a, i, ruleBndesR1, []string{fieldQuery, fieldPage})
	out := bndes.DatasetSearchQuery{Query: q.reqStr(fieldQuery), Page: q.optPage(ruleBndesR1)}
	return out, q.err
}
