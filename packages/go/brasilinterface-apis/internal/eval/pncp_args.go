package eval

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/pncp"

const (
	rulePncpR2   = "pncp.R2"
	fieldEndDate = "endDate"
)

// argTenderQuery is argument i as the query of pncp.listTenders.
func argTenderQuery(a []any, i int) (pncp.TenderQuery, error) {
	q := openQuery(a, i, rulePncpR2, []string{fieldStartDate, fieldEndDate, fieldModality, fieldPage})
	out := pncp.TenderQuery{
		StartDate: q.reqStr(fieldStartDate), EndDate: q.reqStr(fieldEndDate),
		Modality: q.reqInt(fieldModality), Page: q.optPage(rulePncpR2),
	}
	return out, q.err
}
