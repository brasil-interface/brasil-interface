// Package ibgesidra queries IBGE aggregate tables through the public SIDRA REST API (ibgeSidra.R1 to R8).
package ibgesidra

import (
	"cmp"
	"context"
	"encoding/json"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	function           = "ibgeSidra.query"
	baseURL            = "https://apisidra.ibge.gov.br"
	maxClassifications = 10
	firstDimIndex      = 4
	headerNC           = "Nível Territorial (Código)"
	headerV            = "Valor"
)

var (
	digitsRe    = regexp.MustCompile(`^\d+$`)
	territoryRe = regexp.MustCompile(`^(?:all|\d+(?:[,-]\d+)*)$`)
	variableRe  = regexp.MustCompile(`^(?:all|allxp|\d+(?:,\d+)*)$`)
	periodRe    = regexp.MustCompile(`^(?:all|last|first|(?:last|first) [1-9]\d*|\d+(?:[,-]\d+)*)$`)
	decimalRe   = regexp.MustCompile(`^-?\d+(?:\.\d+)?$`)
	rangeCodeRe = regexp.MustCompile(`^[A-WYZ]$`)
	dimNameRe   = regexp.MustCompile(`^D(\d+)N$`)
)

var specialMarks = map[string]string{
	"-":   "zero",
	"..":  "not_applicable",
	"...": "not_available",
	"X":   "suppressed",
}

// SidraClassificationFilter is one classification filter in SidraQuery (ibgeSidra.R1, R2).
type SidraClassificationFilter struct {
	ID         string
	Categories string
}

// SidraQuery holds the parameters for an IBGE SIDRA aggregate table query (ibgeSidra.R1, R2).
type SidraQuery struct {
	Table           string
	TerritoryLevel  string
	Territory       string
	Variable        string
	Period          string
	Classifications []SidraClassificationFilter
}

// SidraCategory is one classification dimension returned on a SIDRA data row (ibgeSidra.R4).
type SidraCategory struct {
	Classification string `json:"classification"`
	Code           string `json:"code"`
	Name           string `json:"name"`
}

// SidraValue is one data row returned by IBGE SIDRA (ibgeSidra.R4, R5).
// Exact decimal text is preserved in Value; IBGE conventional symbols map to nil Value plus Status.
type SidraValue struct {
	LevelCode       string          `json:"levelCode"`
	LevelName       string          `json:"levelName"`
	TerritoryCode   string          `json:"territoryCode"`
	TerritoryName   string          `json:"territoryName"`
	VariableCode    string          `json:"variableCode"`
	VariableName    string          `json:"variableName"`
	PeriodCode      string          `json:"periodCode"`
	PeriodName      string          `json:"periodName"`
	UnitCode        *string         `json:"unitCode"`
	UnitName        *string         `json:"unitName"`
	Classifications []SidraCategory `json:"classifications"`
	Value           *string         `json:"value"`
	Status          *string         `json:"status"`
	RangeCode       *string         `json:"rangeCode"`
}

type slot struct {
	index int
	label string
}

func checkText(field, value string, re *regexp.Regexp) (string, error) {
	if !utf8.ValidString(value) {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, field, "ibgeSidra.R1", field+" must be valid text",
		)
	}
	if client.OverCap(value) {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, field, "ibgeSidra.R1", field+" is over 256 code points",
		)
	}
	text := client.Trim(value)
	if text == "" {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, field, "ibgeSidra.R1", field+" is empty",
		)
	}
	if !re.MatchString(text) {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, field, "ibgeSidra.R2", field+" has an invalid SIDRA value",
		)
	}
	return text, nil
}

func reqStr(row map[string]json.RawMessage, key string) (string, bool) {
	var s *string
	if err := strictjson.Unmarshal(row[key], &s); err != nil || s == nil {
		return "", false
	}
	return *s, true
}

func optStr(row map[string]json.RawMessage, key string) (*string, bool) {
	raw, exists := row[key]
	if !exists || string(raw) == "null" {
		return nil, true
	}
	var s string
	if err := strictjson.Unmarshal(raw, &s); err != nil {
		return nil, false
	}
	if s == "" {
		return nil, true
	}
	return &s, true
}

type parsedValue struct {
	value, status, rangeCode *string
}

func valueOf(row map[string]json.RawMessage) (parsedValue, bool) {
	raw, exists := reqStr(row, "V")
	if !exists {
		return parsedValue{}, false
	}
	if mark, isMark := specialMarks[raw]; isMark {
		return parsedValue{status: &mark}, true
	}
	if rangeCodeRe.MatchString(raw) {
		rangeStatus := "range"
		return parsedValue{status: &rangeStatus, rangeCode: &raw}, true
	}
	if decimalRe.MatchString(raw) {
		return parsedValue{value: &raw}, true
	}
	return parsedValue{}, false
}

func validHeader(row map[string]json.RawMessage) bool {
	hnc, ok1 := reqStr(row, "NC")
	hv, ok2 := reqStr(row, "V")
	return ok1 && ok2 && hnc == headerNC && hv == headerV
}

func parseSlot(header map[string]json.RawMessage, key string) (s slot, keep, ok bool) {
	m := dimNameRe.FindStringSubmatch(key)
	if m == nil {
		return slot{}, false, true
	}
	idx, _ := strconv.Atoi(m[1]) // an index over the range is the largest one, which no row has
	if idx < firstDimIndex {
		return slot{}, false, true
	}
	label, ok := reqStr(header, key)
	if !ok {
		return slot{}, false, false
	}
	return slot{index: idx, label: label}, true, true
}

func classificationSlots(header map[string]json.RawMessage) ([]slot, bool) {
	var slots []slot
	for key := range header {
		s, keep, ok := parseSlot(header, key)
		if !ok {
			return nil, false
		}
		if keep {
			slots = append(slots, s)
		}
	}
	slices.SortFunc(slots, func(a, b slot) int { return cmp.Compare(a.index, b.index) })
	return slots, true
}

type rowReader struct {
	row map[string]json.RawMessage
	ok  bool
}

func (r *rowReader) req(key string) string {
	if !r.ok {
		return ""
	}
	v, ok := reqStr(r.row, key)
	if !ok {
		r.ok = false
	}
	return v
}

func (r *rowReader) opt(key string) *string {
	if !r.ok {
		return nil
	}
	v, ok := optStr(r.row, key)
	if !ok {
		r.ok = false
	}
	return v
}

func rowOf(item map[string]json.RawMessage, slots []slot) (SidraValue, bool) {
	if item == nil {
		return SidraValue{}, false
	}
	pv, ok := valueOf(item)
	if !ok {
		return SidraValue{}, false
	}
	rr := rowReader{row: item, ok: true}
	cls := make([]SidraCategory, len(slots))
	for i, s := range slots {
		prefix := "D" + strconv.Itoa(s.index)
		cls[i] = SidraCategory{
			Classification: s.label,
			Code:           rr.req(prefix + "C"),
			Name:           rr.req(prefix + "N"),
		}
	}
	out := SidraValue{
		LevelCode:       rr.req("NC"),
		LevelName:       rr.req("NN"),
		TerritoryCode:   rr.req("D1C"),
		TerritoryName:   rr.req("D1N"),
		VariableCode:    rr.req("D2C"),
		VariableName:    rr.req("D2N"),
		PeriodCode:      rr.req("D3C"),
		PeriodName:      rr.req("D3N"),
		UnitCode:        rr.opt("MC"),
		UnitName:        rr.opt("MN"),
		Classifications: cls,
		Value:           pv.value,
		Status:          pv.status,
		RangeCode:       pv.rangeCode,
	}
	return out, rr.ok
}

func parseBody(c *client.Client, body []byte) ([]SidraValue, error) {
	var rows []map[string]json.RawMessage
	if err := c.Decode(body, &rows); err != nil {
		return nil, err
	}
	if len(rows) == 0 || !validHeader(rows[0]) {
		return nil, c.Shape()
	}
	slots, ok := classificationSlots(rows[0])
	if !ok {
		return nil, c.Shape()
	}
	out := make([]SidraValue, 0, len(rows)-1)
	for _, item := range rows[1:] {
		row, ok := rowOf(item, slots)
		if !ok {
			return nil, c.Shape()
		}
		out = append(out, row)
	}
	return out, nil
}

func classificationSuffix(filters []SidraClassificationFilter) (string, error) {
	if len(filters) > maxClassifications {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, "classifications", "ibgeSidra.R2",
			"classifications accepts at most 10 entries",
		)
	}
	var b strings.Builder
	for _, f := range filters {
		cid, err := checkText("id", f.ID, digitsRe)
		if err != nil {
			return "", err
		}
		cats, err := checkText("categories", f.Categories, territoryRe)
		if err != nil {
			return "", err
		}
		_, _ = b.WriteString("/c" + cid + "/" + cats)
	}
	return b.String(), nil
}

func buildPath(q *SidraQuery) (string, error) {
	var table, level, territory, variable, period string
	specs := []struct {
		field string
		val   string
		re    *regexp.Regexp
		dst   *string
	}{
		{"table", q.Table, digitsRe, &table},
		{"territoryLevel", q.TerritoryLevel, digitsRe, &level},
		{"territory", q.Territory, territoryRe, &territory},
		{"variable", q.Variable, variableRe, &variable},
		{"period", q.Period, periodRe, &period},
	}
	for _, s := range specs {
		checked, err := checkText(s.field, s.val, s.re)
		if err != nil {
			return "", err
		}
		*s.dst = checked
	}
	suffix, err := classificationSuffix(q.Classifications)
	if err != nil {
		return "", err
	}
	encoded := strings.ReplaceAll(period, " ", "%20")
	return "/values/t/" + table + "/n" + level + "/" + territory + "/v/" + variable + "/p/" + encoded + suffix, nil
}

// Query fetches values from an IBGE SIDRA aggregate table.
// Live API enforces a limit of 100,000 values per request and returns HTTP 400 (mapped to invalid_input).
func Query(ctx context.Context, query *SidraQuery, opts ...apis.Option) ([]SidraValue, error) {
	c, err := client.New(ctx, function, baseURL, opts)
	if err != nil {
		return nil, err
	}
	if query == nil {
		return nil, client.Refuse(
			function, apis.KindInvalidArgument, "query", "ibgeSidra.R1", "query must be an object",
		)
	}
	path, err := buildPath(query)
	if err != nil {
		return nil, err
	}
	reply, err := c.Refusing("query", "ibgeSidra.R6").Get(ctx, path)
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, "ibgeSidra.R6", "HTTP 404")
	}
	return parseBody(c, reply.Body)
}
