package eval

import (
	"errors"
	"maps"
	"math"
	"slices"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/bcbrates"
)

const (
	ruleRatesR1    = "bcbRates.R1"
	ruleRatesR2    = "bcbRates.R2"
	ruleRatesR3    = "bcbRates.R3"
	ruleRatesR9    = "bcbRates.R9"
	fieldPage      = "page"
	fieldModality  = "modality"
	fieldStartDate = "startDate"
	fieldYearMonth = "yearMonth"
)

func checkAllowedKeys(raw map[string]any, allowed map[string]bool) error {
	for _, key := range slices.Sorted(maps.Keys(raw)) {
		if !allowed[key] {
			return invalidArgError{field: key, rule: ruleOptKeys, message: "unknown field " + key}
		}
	}
	return nil
}

func optString(raw map[string]any, key, rule string) (*string, error) {
	v, exists := raw[key]
	if !exists || v == nil {
		return nil, nil //nolint:nilnil // nil pointer means optional field omitted
	}
	s, ok := v.(string)
	if !ok {
		return nil, invalidArgError{field: key, rule: rule, message: key + " must be a string"}
	}
	return &s, nil
}

func optInt(raw map[string]any, key, rule string) (*int64, error) {
	v, exists := raw[key]
	if !exists || v == nil {
		return nil, nil //nolint:nilnil // nil pointer means optional field omitted
	}
	f, ok := v.(float64)
	if !ok || f != math.Trunc(f) || f < math.MinInt64 || f >= math.MaxInt64 {
		return nil, invalidArgError{field: key, rule: rule, message: key + " must be an integer"}
	}
	n := int64(f)
	return &n, nil
}

func argHomeLoanRatesQuery(a []any, i int) (bcbrates.HomeLoanRatesQuery, error) {
	if i >= len(a) {
		return bcbrates.HomeLoanRatesQuery{}, errors.New("missing argument")
	}
	raw, ok := a[i].(map[string]any)
	if !ok {
		return bcbrates.HomeLoanRatesQuery{}, invalidArgError{
			field: fieldQuery, rule: ruleRatesR1, message: notObjectMsg,
		}
	}
	allowed := map[string]bool{fieldYearMonth: true, fieldModality: true, fieldPage: true}
	if err := checkAllowedKeys(raw, allowed); err != nil {
		return bcbrates.HomeLoanRatesQuery{}, err
	}
	ym, ok := raw[fieldYearMonth].(string)
	if !ok {
		return bcbrates.HomeLoanRatesQuery{}, invalidArgError{
			field: fieldYearMonth, rule: ruleRatesR1, message: "yearMonth must be a string",
		}
	}
	mod, err := optString(raw, fieldModality, ruleRatesR2)
	if err != nil {
		return bcbrates.HomeLoanRatesQuery{}, err
	}
	page, err := optInt(raw, fieldPage, ruleRatesR3)
	if err != nil {
		return bcbrates.HomeLoanRatesQuery{}, err
	}
	return bcbrates.HomeLoanRatesQuery{YearMonth: ym, Modality: mod, Page: page}, nil
}

func argDailyRatesQuery(a []any, i int) (bcbrates.DailyRatesQuery, error) {
	if i >= len(a) {
		return bcbrates.DailyRatesQuery{}, errors.New("missing argument")
	}
	raw, ok := a[i].(map[string]any)
	if !ok {
		return bcbrates.DailyRatesQuery{}, invalidArgError{
			field: fieldQuery, rule: ruleRatesR1, message: notObjectMsg,
		}
	}
	allowed := map[string]bool{fieldStartDate: true, "segment": true, fieldModality: true, fieldPage: true}
	if err := checkAllowedKeys(raw, allowed); err != nil {
		return bcbrates.DailyRatesQuery{}, err
	}
	sd, ok := raw[fieldStartDate].(string)
	if !ok {
		return bcbrates.DailyRatesQuery{}, invalidArgError{
			field: fieldStartDate, rule: ruleRatesR9, message: "startDate must be a string",
		}
	}
	seg, err := optString(raw, "segment", ruleRatesR9)
	if err != nil {
		return bcbrates.DailyRatesQuery{}, err
	}
	mod, err := optString(raw, fieldModality, ruleRatesR2)
	if err != nil {
		return bcbrates.DailyRatesQuery{}, err
	}
	page, err := optInt(raw, fieldPage, ruleRatesR3)
	if err != nil {
		return bcbrates.DailyRatesQuery{}, err
	}
	return bcbrates.DailyRatesQuery{StartDate: sd, Segment: seg, Modality: mod, Page: page}, nil
}
