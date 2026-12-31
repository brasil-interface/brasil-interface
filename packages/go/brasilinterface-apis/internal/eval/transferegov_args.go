package eval

import "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/transferegov"

const (
	ruleTransferegovR1   = "transferegov.R1"
	fieldBeneficiaryCnpj = "beneficiaryCnpj"
)

// argActionPlanQuery is argument i as the query of transferegov.listActionPlans.
func argActionPlanQuery(a []any, i int) (transferegov.ActionPlanQuery, error) {
	q := openQuery(a, i, ruleTransferegovR1, []string{fieldYear, fieldBeneficiaryCnpj, fieldPage})
	out := transferegov.ActionPlanQuery{
		Year: q.optInt(fieldYear), BeneficiaryCnpj: q.optStr(fieldBeneficiaryCnpj, ruleTransferegovR1),
		Page: q.optInt(fieldPage),
	}
	return out, q.err
}
