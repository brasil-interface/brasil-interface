// Package siconfi reads federative entities and fiscal reports (RREO, RGF, DCA) from the Tesouro Nacional SICONFI
// ORDS API (siconfi.R1 to R10).
package siconfi

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
)

const (
	baseURL      = "https://apidatalake.tesouro.gov.br"
	prefix       = "/ords/siconfi/tt"
	maxPages     = 20
	yearMin      = 1
	yearMax      = 9999
	entityMin    = 1
	entityMax    = 9_999_999
	rreoMax      = 6
	rgfQuadMax   = 3
	rgfSemMax    = 2
	jsonNull     = "null"
	fnEntities   = "siconfi.listEntities"
	fnRreo       = "siconfi.getRreo"
	fnRgf        = "siconfi.getRgf"
	fnDca        = "siconfi.getDca"
	rulePaginate = "siconfi.R2"
	ruleEntities = "siconfi.R3"
	ruleRreo     = "siconfi.R4"
	ruleRgf      = "siconfi.R5"
	ruleDca      = "siconfi.R6"
	ruleAnnex    = "siconfi.R7"
	ruleErrors   = "siconfi.R9"
)

func encodeValue(v string) string {
	return strings.ReplaceAll(url.QueryEscape(v), "+", "%20")
}

func wholeArg(fn, field, rule string, v, lo, hi int64) error {
	if v < lo || v > hi {
		return client.Refuse(fn, apis.KindInvalidArgument, field, rule, fmt.Sprintf("%s must be between %d and %d", field, lo, hi))
	}
	return nil
}

func annexArg(fn string, raw string, given bool) (string, error) {
	if !given {
		return "", nil
	}
	if client.OverCap(raw) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "annex", ruleAnnex, "annex is over 256 code points")
	}
	if !utf8.ValidString(raw) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "annex", ruleAnnex, "annex is not valid text")
	}
	text := client.Trim(raw)
	if text == "" {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "annex", ruleAnnex, "annex is empty")
	}
	return text, nil
}

func powerArg(raw string) (string, error) {
	if client.OverCap(raw) {
		return "", client.Refuse(fnRgf, apis.KindInvalidArgument, "power", ruleRgf, "power is over 256 code points")
	}
	if !utf8.ValidString(raw) {
		return "", client.Refuse(fnRgf, apis.KindInvalidInput, "power", ruleRgf, "power is not valid text")
	}
	text := client.Trim(raw)
	if len(text) != 1 {
		return "", client.Refuse(fnRgf, apis.KindInvalidArgument, "power", ruleRgf, "power must be E, L, J, M or D")
	}
	switch upper := strings.ToUpper(text); upper {
	case "E", "L", "J", "M", "D":
		return upper, nil
	default:
		return "", client.Refuse(fnRgf, apis.KindInvalidArgument, "power", ruleRgf, "power must be E, L, J, M or D")
	}
}

func statementParam(fn, rule string, v StatementType, std, simp string) (string, error) {
	switch v {
	case StatementStandard:
		return std, nil
	case StatementSimplified:
		return simp, nil
	default:
		return "", client.Refuse(fn, apis.KindInvalidArgument, "statementType", rule, "invalid statementType")
	}
}

func periodicityParam(v Periodicity) (string, int64, error) {
	switch v {
	case PeriodicityQuadrimestral:
		return "Q", rgfQuadMax, nil
	case PeriodicitySemestral:
		return "S", rgfSemMax, nil
	default:
		return "", 0, client.Refuse(fnRgf, apis.KindInvalidArgument, "periodicity", ruleRgf, "invalid periodicity")
	}
}

func fetchAll(ctx context.Context, c *client.Client, path string) ([]json.RawMessage, error) {
	var out []json.RawMessage
	offset := 0
	sep := "?"
	if strings.Contains(path, "?") {
		sep = "&"
	}
	for range maxPages {
		pagePath := path
		if offset > 0 {
			pagePath = fmt.Sprintf("%s%soffset=%d", path, sep, offset)
		}
		reply, err := c.Get(ctx, pagePath)
		if err != nil {
			return nil, err
		}
		if reply.NotFound {
			return nil, c.Error(apis.KindNotFound, ruleErrors, "HTTP 404")
		}
		var page struct {
			Items   []json.RawMessage `json:"items"`
			HasMore *bool             `json:"hasMore"`
		}
		if err := c.Decode(reply.Body, &page); err != nil {
			return nil, err
		}
		if page.Items == nil || page.HasMore == nil {
			return nil, c.Error(apis.KindUpstream, rulePaginate, "reply missing items or hasMore")
		}
		if *page.HasMore && len(page.Items) == 0 {
			return nil, c.Error(apis.KindUpstream, rulePaginate, "empty page with hasMore=true")
		}
		out = append(out, page.Items...)
		if !*page.HasMore {
			return out, nil
		}
		offset += len(page.Items)
	}
	return nil, c.Error(apis.KindUpstream, rulePaginate, "too many pages")
}

// ListEntities lists the federative entities registered in SICONFI (`/entes`).
func ListEntities(ctx context.Context, opts ...apis.Option) ([]Entity, error) {
	c, err := client.New(ctx, fnEntities, baseURL, opts)
	if err != nil {
		return nil, err
	}
	rows, err := fetchAll(ctx, c, prefix+"/entes")
	if err != nil {
		return nil, err
	}
	out := make([]Entity, 0, len(rows))
	for _, raw := range rows {
		var row rawEntity
		if err := c.Decode(raw, &row); err != nil {
			return nil, err
		}
		r := reader{ok: true}
		capText := client.Trim(r.text(row.Capital))
		e := Entity{
			IbgeCode:   r.count(row.IbgeCode),
			Name:       r.text(row.Name),
			Region:     r.text(row.Region),
			UF:         r.optText(row.UF),
			Sphere:     r.text(row.Sphere),
			Year:       r.count(row.Year),
			Population: r.count(row.Population),
			CNPJ:       r.text(row.CNPJ),
		}
		if !r.ok {
			return nil, c.Shape()
		}
		switch capText {
		case "1":
			e.IsCapital = true
		case "0":
			e.IsCapital = false
		default:
			return nil, c.Error(apis.KindUpstream, ruleEntities, "invalid capital flag")
		}
		out = append(out, e)
	}
	return out, nil
}

// GetRreo queries rows from the Summary Budget Execution Report (`/rreo`).
func GetRreo(ctx context.Context, year, period, entityCode int64, opts ...GetRreoOption) ([]RreoEntry, error) {
	stmt := StatementStandard
	var annexRaw string
	annexGiven := false
	clientOpts := make([]apis.Option, 0, len(opts))
	for _, opt := range opts {
		switch o := opt.(type) {
		case rreoStatementOpt:
			stmt = o.v
		case rreoAnnexOpt:
			annexRaw, annexGiven = o.v, true
		case apis.Option:
			clientOpts = append(clientOpts, o)
		}
	}
	c, err := client.New(ctx, fnRreo, baseURL, clientOpts)
	if err != nil {
		return nil, err
	}
	stmtText, err := statementParam(fnRreo, ruleRreo, stmt, "RREO", "RREO Simplificado")
	if err != nil {
		return nil, err
	}
	annex, err := annexArg(fnRreo, annexRaw, annexGiven)
	if err != nil {
		return nil, err
	}
	if err := wholeArg(fnRreo, "year", ruleRreo, year, yearMin, yearMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnRreo, "period", ruleRreo, period, 1, rreoMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnRreo, "entityCode", ruleRreo, entityCode, entityMin, entityMax); err != nil {
		return nil, err
	}
	path := fmt.Sprintf("%s/rreo?an_exercicio=%d&nr_periodo=%d&co_tipo_demonstrativo=%s&id_ente=%d",
		prefix, year, period, encodeValue(stmtText), entityCode)
	if annexGiven {
		path += "&no_anexo=" + encodeValue(annex)
	}
	rows, err := fetchAll(ctx, c, path)
	if err != nil {
		return nil, err
	}
	out := make([]RreoEntry, 0, len(rows))
	for _, raw := range rows {
		var row rawRreo
		if err := c.Decode(raw, &row); err != nil {
			return nil, err
		}
		r := reader{ok: true}
		e := RreoEntry{
			Year:          r.count(row.Year),
			StatementType: r.text(row.StatementType),
			Period:        r.count(row.Period),
			Periodicity:   r.text(row.Periodicity),
			Institution:   r.text(row.Institution),
			IbgeCode:      r.count(row.IbgeCode),
			UF:            r.text(row.UF),
			Population:    r.count(row.Population),
			Annex:         r.text(row.Annex),
			Sphere:        r.text(row.Sphere),
			Label:         r.text(row.Label),
			Column:        r.text(row.Column),
			AccountCode:   r.text(row.AccountCode),
			Account:       r.text(row.Account),
			Value:         r.decimal(row.Value),
		}
		if !r.ok {
			return nil, c.Shape()
		}
		out = append(out, e)
	}
	return out, nil
}

// GetRgf queries rows from the Fiscal Management Report (`/rgf`).
func GetRgf(ctx context.Context, year, period, entityCode int64, power string, opts ...GetRgfOption) ([]RgfEntry, error) {
	periodicity := PeriodicityQuadrimestral
	stmt := StatementStandard
	var annexRaw string
	annexGiven := false
	clientOpts := make([]apis.Option, 0, len(opts))
	for _, opt := range opts {
		switch o := opt.(type) {
		case rgfPeriodicityOpt:
			periodicity = o.v
		case rgfStatementOpt:
			stmt = o.v
		case rgfAnnexOpt:
			annexRaw, annexGiven = o.v, true
		case apis.Option:
			clientOpts = append(clientOpts, o)
		}
	}
	c, err := client.New(ctx, fnRgf, baseURL, clientOpts)
	if err != nil {
		return nil, err
	}
	perCode, pMax, err := periodicityParam(periodicity)
	if err != nil {
		return nil, err
	}
	stmtText, err := statementParam(fnRgf, ruleRgf, stmt, "RGF", "RGF Simplificado")
	if err != nil {
		return nil, err
	}
	annex, err := annexArg(fnRgf, annexRaw, annexGiven)
	if err != nil {
		return nil, err
	}
	if err := wholeArg(fnRgf, "year", ruleRgf, year, yearMin, yearMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnRgf, "period", ruleRgf, period, 1, pMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnRgf, "entityCode", ruleRgf, entityCode, entityMin, entityMax); err != nil {
		return nil, err
	}
	pw, err := powerArg(power)
	if err != nil {
		return nil, err
	}
	path := fmt.Sprintf("%s/rgf?an_exercicio=%d&in_periodicidade=%s&nr_periodo=%d&co_tipo_demonstrativo=%s&co_poder=%s&id_ente=%d",
		prefix, year, perCode, period, encodeValue(stmtText), pw, entityCode)
	if annexGiven {
		path += "&no_anexo=" + encodeValue(annex)
	}
	rows, err := fetchAll(ctx, c, path)
	if err != nil {
		return nil, err
	}
	out := make([]RgfEntry, 0, len(rows))
	for _, raw := range rows {
		var row rawRgf
		if err := c.Decode(raw, &row); err != nil {
			return nil, err
		}
		r := reader{ok: true}
		e := RgfEntry{
			Year:        r.count(row.Year),
			Period:      r.count(row.Period),
			Periodicity: r.text(row.Periodicity),
			Institution: r.text(row.Institution),
			IbgeCode:    r.count(row.IbgeCode),
			UF:          r.text(row.UF),
			Power:       r.text(row.Power),
			Population:  r.count(row.Population),
			Annex:       r.text(row.Annex),
			Sphere:      r.text(row.Sphere),
			Label:       r.text(row.Label),
			Column:      r.text(row.Column),
			AccountCode: r.text(row.AccountCode),
			Account:     r.text(row.Account),
			Value:       r.decimal(row.Value),
		}
		if !r.ok {
			return nil, c.Shape()
		}
		out = append(out, e)
	}
	return out, nil
}

// GetDca queries rows from the Annual Accounts Statement (`/dca`).
func GetDca(ctx context.Context, year, entityCode int64, opts ...GetDcaOption) ([]DcaEntry, error) {
	var annexRaw string
	annexGiven := false
	clientOpts := make([]apis.Option, 0, len(opts))
	for _, opt := range opts {
		switch o := opt.(type) {
		case dcaAnnexOpt:
			annexRaw, annexGiven = o.v, true
		case apis.Option:
			clientOpts = append(clientOpts, o)
		}
	}
	c, err := client.New(ctx, fnDca, baseURL, clientOpts)
	if err != nil {
		return nil, err
	}
	annex, err := annexArg(fnDca, annexRaw, annexGiven)
	if err != nil {
		return nil, err
	}
	if err := wholeArg(fnDca, "year", ruleDca, year, yearMin, yearMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnDca, "entityCode", ruleDca, entityCode, entityMin, entityMax); err != nil {
		return nil, err
	}
	path := fmt.Sprintf("%s/dca?an_exercicio=%d&id_ente=%d", prefix, year, entityCode)
	if annexGiven {
		path += "&no_anexo=" + encodeValue(annex)
	}
	rows, err := fetchAll(ctx, c, path)
	if err != nil {
		return nil, err
	}
	out := make([]DcaEntry, 0, len(rows))
	for _, raw := range rows {
		var row rawDca
		if err := c.Decode(raw, &row); err != nil {
			return nil, err
		}
		r := reader{ok: true}
		e := DcaEntry{
			Year:        r.count(row.Year),
			Institution: r.text(row.Institution),
			IbgeCode:    r.count(row.IbgeCode),
			UF:          r.text(row.UF),
			Annex:       r.text(row.Annex),
			Label:       r.text(row.Label),
			Column:      r.text(row.Column),
			AccountCode: r.text(row.AccountCode),
			Account:     r.text(row.Account),
			Value:       r.decimal(row.Value),
			Population:  r.count(row.Population),
		}
		if !r.ok {
			return nil, c.Shape()
		}
		out = append(out, e)
	}
	return out, nil
}
