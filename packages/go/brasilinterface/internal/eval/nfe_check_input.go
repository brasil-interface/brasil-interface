package eval

import (
	"errors"
	"maps"
	"math"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nfecheck"
)

var (
	nfeCheckFields = []string{
		"accessKey", "issuerCnpj", "recipientDocument",
		"productsTotalCents", "discountCents", "icmsDesonCents", "additionsCents", "invoiceTotalCents",
	}
	nfeCheckItemFields = []string{
		"ncmCode", "cfopCode", "taxSituation", "quantity", "unitPrice", "itemTotalCents",
	}
)

const (
	fieldFields       = "fields"
	ruleNfeCheckField = "nfeCheck.R3"
	ruleNfeItemField  = "nfeCheck.R4"
)

func readRecordMap(a []any, i int, allowed []string, rule string) (map[string]any, error) {
	if i >= len(a) {
		return nil, errors.New("missing argument")
	}
	rec, ok := a[i].(map[string]any)
	if !ok {
		return nil, invalidArgError{field: fieldFields, rule: rule, message: "fields is not an object"}
	}
	for _, key := range slices.Sorted(maps.Keys(rec)) {
		if !slices.Contains(allowed, key) {
			return nil, invalidArgError{field: key, rule: ruleUnknownOption, message: "unknown field"}
		}
	}
	return rec, nil
}

func readReqString(rec map[string]any, name, rule string) (string, error) {
	raw, ok := rec[name]
	if !ok {
		return "", invalidArgError{field: name, rule: rule, message: "missing " + name}
	}
	s, ok := raw.(string)
	if !ok {
		return "", invalidArgError{field: name, rule: rule, message: "bad " + name}
	}
	return s, nil
}

func readReqInt(rec map[string]any, name, rule string) (int64, error) {
	raw, ok := rec[name]
	if !ok {
		return 0, invalidArgError{field: name, rule: rule, message: "missing " + name}
	}
	f, ok := raw.(float64)
	if !ok || math.Trunc(f) != f || f < math.MinInt64 || f >= float64(math.MaxInt64) {
		return 0, invalidArgError{field: name, rule: rule, message: "bad " + name}
	}
	return int64(f), nil
}

func argNfeCheckInput(a []any, i int) (*nfecheck.Input, error) {
	rec, err := readRecordMap(a, i, nfeCheckFields, ruleNfeCheckField)
	if err != nil {
		return nil, err
	}
	sVals := make([]string, 3)
	for k := range 3 {
		sVals[k], err = readReqString(rec, nfeCheckFields[k], ruleNfeCheckField)
		if err != nil {
			return nil, err
		}
	}
	iVals := make([]int64, 5)
	for k := range 5 {
		iVals[k], err = readReqInt(rec, nfeCheckFields[3+k], ruleNfeCheckField)
		if err != nil {
			return nil, err
		}
	}
	return &nfecheck.Input{
		AccessKey: sVals[0], IssuerCnpj: sVals[1], RecipientDocument: sVals[2],
		ProductsTotalCents: iVals[0], DiscountCents: iVals[1], IcmsDesonCents: iVals[2],
		AdditionsCents: iVals[3], InvoiceTotalCents: iVals[4],
	}, nil
}

func argNfeCheckItemInput(a []any, i int) (*nfecheck.ItemInput, error) {
	rec, err := readRecordMap(a, i, nfeCheckItemFields, ruleNfeItemField)
	if err != nil {
		return nil, err
	}
	sVals := make([]string, 5)
	for k := range 5 {
		sVals[k], err = readReqString(rec, nfeCheckItemFields[k], ruleNfeItemField)
		if err != nil {
			return nil, err
		}
	}
	total, err := readReqInt(rec, nfeCheckItemFields[5], ruleNfeItemField)
	if err != nil {
		return nil, err
	}
	return &nfecheck.ItemInput{
		NcmCode: sVals[0], CfopCode: sVals[1], TaxSituation: sVals[2],
		Quantity: sVals[3], UnitPrice: sVals[4], ItemTotalCents: total,
	}, nil
}
