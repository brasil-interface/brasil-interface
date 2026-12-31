package eval_test

import (
	"maps"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/eval"
)

// validArgs is the arguments of one valid call of each function. It fails for a function the registry serves that has
// none, so a new function cannot slip past the tests that walk the list.
func validArgs(t *testing.T) map[string][]any {
	t.Helper()
	calls := dataArgs()
	maps.Copy(calls, lookupArgs())
	maps.Copy(calls, governmentArgs())
	for _, fn := range eval.Functions() {
		if _, ok := calls[fn]; !ok {
			t.Errorf("%s has no arguments here", fn)
		}
	}
	return calls
}

// dataArgs is the calls of the statistics and finance services.
func dataArgs() map[string][]any {
	return map[string][]any{
		"aneel.listTariffFlags":      {1},
		"aneel.searchDatasets":       {map[string]any{keyQuery: "tarifa"}},
		bcbSgs:                       {433, day, nextDay},
		"bcbSgs.selic":               {day, nextDay},
		"bcbSgs.ipca":                {day, nextDay},
		"bcbSgs.cdi":                 {day, nextDay},
		"bcbPtax.getRate":            {"USD", day},
		"bcbFocus.getExpectations":   {"IPCA"},
		"tcu.listRulings":            {0, 1},
		"tcu.listDebarredCompanies":  {},
		"bcbRates.listHomeLoanRates": {map[string]any{keyYearMonth: testYearMonth}},
		"bcbRates.listDailyRates":    {map[string]any{keyStartDate: testStartDate}},
		"bcbRates.listDailyPeriods":  {},
		"bndes.searchDatasets":       {map[string]any{keyQuery: "infraestrutura"}},
		"bndes.getDataset":           {"exemplo"},
		listStates:                   {},
		"ibge.listRegions":           {},
		listMunicipalities:           {"SP"},
		"ibge.getMunicipality":       {"1302603"},
		"ibge.getCnae":               {"4929902"},
		"ibgeSidra.query": {map[string]any{
			sidraTable: "1612", sidraLevel: "1", sidraTerritory: sidraAll,
			sidraVariable: "214", sidraPeriod: "2023",
		}},
		"ipeadata.getMetadata": {ipeadataSeries},
		"ipeadata.getValues":   {ipeadataSeries},
	}
}

// lookupArgs is the calls of the services that look up one code or place.
func lookupArgs() map[string][]any {
	return map[string][]any{
		"brasilApi.banks":                  {},
		"brasilApi.cnpj":                   {"00344163000191"},
		"brasilApi.ddd":                    {"11"},
		"brasilApi.holidays":               {2026},
		"brasilApi.fipe":                   {},
		"brasilApi.isbn":                   {"9788535902778"},
		"brasilApi.ncm":                    {"84713012"},
		"brasilApi.pixParticipants":        {},
		"brasilApi.registroBrAvailability": {"exemplo.com.br"},
		"brasilApi.rates":                  {},
		"brasilApi.cptec":                  {244},
		listDeputies:                       {"RR"},
		"camara.getDeputy":                 {220538},
		"camara.listBills":                 {"PEC", 2023, 1},
		"camara.getBill":                   {2196833},
		"cep.getAddressInfo":               {"01001000"},
		getInfoByAddress:                   {"SP", "São Paulo", "Paulista"},
	}
}

// governmentArgs is the calls of the public accounts, legislature and procurement services.
func governmentArgs() map[string][]any {
	return map[string][]any{
		"siconfi.listEntities": nil,
		fnGetRreo:              {map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 3550308}},
		fnGetRgf: {
			map[string]any{keyYear: 2024, keyPeriod: 1, keyEntity: 3550308, keyPower: "E"},
		},
		"siconfi.getDca":      {map[string]any{keyYear: 2023, keyEntity: 3550308}},
		"senado.listSenators": {},
		"senado.getSenator":   {5672},
		"senado.getMatter":    {160000},
		"pncp.listTenders": {
			map[string]any{"startDate": day, "endDate": nextDay, "modality": float64(6)},
		},
		"pncp.getOrgan":                {"11222333000181"},
		"tceSp.listMunicipalities":     {},
		"tceSp.listRevenues":           {map[string]any{"municipality": tceSpSlug, "year": 2024, "month": 1}},
		"transferegov.listActionPlans": {map[string]any{}},
	}
}
