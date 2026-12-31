package eval

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/aneel"

const (
	ruleAneelR1 = "aneel.R1"
	ruleAneelR4 = "aneel.R4"
)

// argAneelDatasetSearchQuery is argument i as the query of aneel.searchDatasets.
func argAneelDatasetSearchQuery(a []any, i int) (aneel.DatasetSearchQuery, error) {
	q := openQuery(a, i, ruleAneelR4, []string{fieldQuery, fieldPage})
	out := aneel.DatasetSearchQuery{Query: q.reqStr(fieldQuery)}
	q.rule = ruleAneelR1 // the page follows the rule of listTariffFlags
	out.Page = q.optInt(fieldPage)
	return out, q.err
}
