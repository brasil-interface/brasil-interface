package eval

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/tcesp"

const (
	ruleTceSpR2       = "tceSp.R2"
	fieldMunicipality = "municipality"
	fieldMonth        = "month"
)

// argRevenueQuery is argument i as the query of tceSp.listRevenues.
func argRevenueQuery(a []any, i int) (tcesp.RevenueQuery, error) {
	q := openQuery(a, i, ruleTceSpR2, []string{fieldMunicipality, fieldYear, fieldMonth})
	out := tcesp.RevenueQuery{
		Municipality: q.reqStr(fieldMunicipality), Year: q.reqInt(fieldYear), Month: q.reqInt(fieldMonth),
	}
	return out, q.err
}
