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
	yearMax      = 9999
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
	// The SICONFI API parameter and JSON field use the Portuguese word (split so misspell does not flag it).
	fieldStatement = "demon" + "strativo"
	paramStatement = "co_tipo_" + fieldStatement
)

func encodeValue(v string) string {
	return strings.ReplaceAll(url.QueryEscape(v), "+", "%20")
}

func wholeArg(fn, field, rule string, v, hi int64) error {
	if v < 1 || v > hi {
		return client.Refuse(fn, apis.KindInvalidArgument, field, rule,
			fmt.Sprintf("%s must be between 1 and %d", field, hi))
	}
	return nil
}

type parsedOpts struct {
	per   Periodicity
	stmt  StatementType
	annex *string
	cOpts []apis.Option
}

func annexArg(fn string, raw *string) (string, error) {
	if raw == nil {
		return "", nil
	}
	if client.OverCap(*raw) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "annex", ruleAnnex, "annex is over 256 code points")
	}
	if !utf8.ValidString(*raw) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "annex", ruleAnnex, "annex is not valid text")
	}
	text := client.Trim(*raw)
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

func periodicityParam(v Periodicity) (code string, pMax int64, err error) {
	switch v {
	case PeriodicityQuadrimestral:
		return "Q", rgfQuadMax, nil
	case PeriodicitySemestral:
		return "S", rgfSemMax, nil
	default:
		return "", 0, client.Refuse(fnRgf, apis.KindInvalidArgument, "periodicity", ruleRgf, "invalid periodicity")
	}
}

func fetchPage(
	ctx context.Context,
	c *client.Client,
	pagePath string,
) (items []json.RawMessage, hasMore bool, err error) {
	reply, err := c.Get(ctx, pagePath)
	if err != nil {
		return nil, false, err
	}
	if reply.NotFound {
		return nil, false, c.Error(apis.KindNotFound, ruleErrors, "HTTP 404")
	}
	var page struct {
		Items   []json.RawMessage `json:"items"`
		HasMore *bool             `json:"hasMore"`
	}
	if err := c.Decode(reply.Body, &page); err != nil {
		return nil, false, err
	}
	if page.Items == nil || page.HasMore == nil {
		return nil, false, c.Error(apis.KindUpstream, rulePaginate, "reply missing items or hasMore")
	}
	if *page.HasMore && len(page.Items) == 0 {
		return nil, false, c.Error(apis.KindUpstream, rulePaginate, "empty page with hasMore=true")
	}
	return page.Items, *page.HasMore, nil
}

func pageURL(path, sep string, offset int) string {
	if offset == 0 {
		return path
	}
	return fmt.Sprintf("%s%soffset=%d", path, sep, offset)
}

func fetchAll(ctx context.Context, c *client.Client, path string) ([]json.RawMessage, error) {
	var out []json.RawMessage
	offset := 0
	sep := "?"
	if strings.Contains(path, "?") {
		sep = "&"
	}
	for range maxPages {
		items, hasMore, err := fetchPage(ctx, c, pageURL(path, sep, offset))
		if err != nil {
			return nil, err
		}
		out = append(out, items...)
		if !hasMore {
			return out, nil
		}
		offset += len(items)
	}
	return nil, c.Error(apis.KindUpstream, rulePaginate, "too many pages")
}

func decodeRow(c *client.Client, raw json.RawMessage) (*reader, error) {
	var fields map[string]json.RawMessage
	if err := c.Decode(raw, &fields); err != nil || fields == nil {
		return nil, c.Shape()
	}
	return &reader{fields: fields, ok: true}, nil
}

func withAnnex(path, annex string) string {
	if annex == "" {
		return path
	}
	return path + "&no_anexo=" + encodeValue(annex)
}

func mapRows[T any](
	ctx context.Context,
	c *client.Client,
	path string,
	convert func(*client.Client, *reader) (T, error),
) ([]T, error) {
	rows, err := fetchAll(ctx, c, path)
	if err != nil {
		return nil, err
	}
	out := make([]T, 0, len(rows))
	for _, raw := range rows {
		r, err := decodeRow(c, raw)
		if err != nil {
			return nil, err
		}
		item, err := convert(c, r)
		if err != nil {
			return nil, err
		}
		out = append(out, item)
	}
	return out, nil
}

func toEntity(c *client.Client, r *reader) (Entity, error) {
	capText := client.Trim(r.text("capital"))
	e := Entity{
		IbgeCode:   r.count("cod_ibge"),
		Name:       r.text("ente"),
		Region:     r.text("regiao"),
		UF:         r.optText("uf"),
		Sphere:     r.text("esfera"),
		Year:       r.count("exercicio"),
		Population: r.count("populacao"),
		CNPJ:       r.text("cnpj"),
	}
	if !r.ok {
		return Entity{}, c.Shape()
	}
	switch capText {
	case "1":
		e.IsCapital = true
	case "0":
		e.IsCapital = false
	default:
		return Entity{}, c.Error(apis.KindUpstream, ruleEntities, "invalid capital flag")
	}
	return e, nil
}

func toRreo(c *client.Client, r *reader) (RreoEntry, error) {
	e := RreoEntry{
		Year:          r.count("exercicio"),
		StatementType: r.text(fieldStatement),
		Period:        r.count("periodo"),
		Periodicity:   r.text("periodicidade"),
		Institution:   r.text("instituicao"),
		IbgeCode:      r.count("cod_ibge"),
		UF:            r.text("uf"),
		Population:    r.count("populacao"),
		Annex:         r.text("anexo"),
		Sphere:        r.text("esfera"),
		Label:         r.text("rotulo"),
		Column:        r.text("coluna"),
		AccountCode:   r.text("cod_conta"),
		Account:       r.text("conta"),
		Value:         r.decimal("valor"),
	}
	if !r.ok {
		return RreoEntry{}, c.Shape()
	}
	return e, nil
}

func toRgf(c *client.Client, r *reader) (RgfEntry, error) {
	e := RgfEntry{
		Year:        r.count("exercicio"),
		Period:      r.count("periodo"),
		Periodicity: r.text("periodicidade"),
		Institution: r.text("instituicao"),
		IbgeCode:    r.count("cod_ibge"),
		UF:          r.text("uf"),
		Power:       r.text("co_poder"),
		Population:  r.count("populacao"),
		Annex:       r.text("anexo"),
		Sphere:      r.text("esfera"),
		Label:       r.text("rotulo"),
		Column:      r.text("coluna"),
		AccountCode: r.text("cod_conta"),
		Account:     r.text("conta"),
		Value:       r.decimal("valor"),
	}
	if !r.ok {
		return RgfEntry{}, c.Shape()
	}
	return e, nil
}

func toDca(c *client.Client, r *reader) (DcaEntry, error) {
	e := DcaEntry{
		Year:        r.count("exercicio"),
		Institution: r.text("instituicao"),
		IbgeCode:    r.count("cod_ibge"),
		UF:          r.text("uf"),
		Annex:       r.text("anexo"),
		Label:       r.text("rotulo"),
		Column:      r.text("coluna"),
		AccountCode: r.text("cod_conta"),
		Account:     r.text("conta"),
		Value:       r.decimal("valor"),
		Population:  r.count("populacao"),
	}
	if !r.ok {
		return DcaEntry{}, c.Shape()
	}
	return e, nil
}

// ListEntities lists the federative entities registered in SICONFI (`/entes`).
func ListEntities(ctx context.Context, opts ...apis.Option) ([]Entity, error) {
	c, err := client.New(ctx, fnEntities, baseURL, opts)
	if err != nil {
		return nil, err
	}
	return mapRows(ctx, c, prefix+"/entes", toEntity)
}

func parseRreoOpts(opts []GetRreoOption) parsedOpts {
	p := parsedOpts{stmt: StatementStandard, cOpts: make([]apis.Option, 0, len(opts))}
	for _, opt := range opts {
		switch o := opt.(type) {
		case rreoStatementOpt:
			p.stmt = o.v
		case rreoAnnexOpt:
			p.annex = &o.v
		case apis.Option:
			p.cOpts = append(p.cOpts, o)
		default:
		}
	}
	return p
}

// GetRreo queries rows from the Summary Budget Execution Report (`/rreo`).
func GetRreo(ctx context.Context, year, period, entityCode int64, opts ...GetRreoOption) ([]RreoEntry, error) {
	po := parseRreoOpts(opts)
	c, err := client.New(ctx, fnRreo, baseURL, po.cOpts)
	if err != nil {
		return nil, err
	}
	stmtText, err := statementParam(fnRreo, ruleRreo, po.stmt, "RREO", "RREO Simplificado")
	if err != nil {
		return nil, err
	}
	annex, err := annexArg(fnRreo, po.annex)
	if err != nil {
		return nil, err
	}
	if err := wholeArg(fnRreo, "year", ruleRreo, year, yearMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnRreo, "period", ruleRreo, period, rreoMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnRreo, "entityCode", ruleRreo, entityCode, entityMax); err != nil {
		return nil, err
	}
	path := fmt.Sprintf("%s/rreo?an_exercicio=%d&nr_periodo=%d&%s=%s&id_ente=%d",
		prefix, year, period, paramStatement, encodeValue(stmtText), entityCode)
	return mapRows(ctx, c, withAnnex(path, annex), toRreo)
}

func parseRgfOpts(opts []GetRgfOption) parsedOpts {
	p := parsedOpts{
		per:   PeriodicityQuadrimestral,
		stmt:  StatementStandard,
		cOpts: make([]apis.Option, 0, len(opts)),
	}
	for _, opt := range opts {
		switch o := opt.(type) {
		case rgfPeriodicityOpt:
			p.per = o.v
		case rgfStatementOpt:
			p.stmt = o.v
		case rgfAnnexOpt:
			p.annex = &o.v
		case apis.Option:
			p.cOpts = append(p.cOpts, o)
		default:
		}
	}
	return p
}

func validateRgfArgs(year, period, entityCode, pMax int64, power string) (string, error) {
	if err := wholeArg(fnRgf, "year", ruleRgf, year, yearMax); err != nil {
		return "", err
	}
	if err := wholeArg(fnRgf, "period", ruleRgf, period, pMax); err != nil {
		return "", err
	}
	if err := wholeArg(fnRgf, "entityCode", ruleRgf, entityCode, entityMax); err != nil {
		return "", err
	}
	return powerArg(power)
}

// GetRgf queries rows from the Fiscal Management Report (`/rgf`).
func GetRgf(
	ctx context.Context,
	year, period, entityCode int64,
	power string,
	opts ...GetRgfOption,
) ([]RgfEntry, error) {
	po := parseRgfOpts(opts)
	c, err := client.New(ctx, fnRgf, baseURL, po.cOpts)
	if err != nil {
		return nil, err
	}
	perCode, pMax, err := periodicityParam(po.per)
	if err != nil {
		return nil, err
	}
	stmtText, err := statementParam(fnRgf, ruleRgf, po.stmt, "RGF", "RGF Simplificado")
	if err != nil {
		return nil, err
	}
	annex, err := annexArg(fnRgf, po.annex)
	if err != nil {
		return nil, err
	}
	pw, err := validateRgfArgs(year, period, entityCode, pMax, power)
	if err != nil {
		return nil, err
	}
	path := fmt.Sprintf("%s/rgf?an_exercicio=%d&in_periodicidade=%s&nr_periodo=%d&%s=%s&co_poder=%s&id_ente=%d",
		prefix, year, perCode, period, paramStatement, encodeValue(stmtText), pw, entityCode)
	return mapRows(ctx, c, withAnnex(path, annex), toRgf)
}

func parseDcaOpts(opts []GetDcaOption) parsedOpts {
	p := parsedOpts{cOpts: make([]apis.Option, 0, len(opts))}
	for _, opt := range opts {
		switch o := opt.(type) {
		case dcaAnnexOpt:
			p.annex = &o.v
		case apis.Option:
			p.cOpts = append(p.cOpts, o)
		default:
		}
	}
	return p
}

// GetDca queries rows from the Annual Accounts Statement (`/dca`).
func GetDca(ctx context.Context, year, entityCode int64, opts ...GetDcaOption) ([]DcaEntry, error) {
	po := parseDcaOpts(opts)
	c, err := client.New(ctx, fnDca, baseURL, po.cOpts)
	if err != nil {
		return nil, err
	}
	annex, err := annexArg(fnDca, po.annex)
	if err != nil {
		return nil, err
	}
	if err := wholeArg(fnDca, "year", ruleDca, year, yearMax); err != nil {
		return nil, err
	}
	if err := wholeArg(fnDca, "entityCode", ruleDca, entityCode, entityMax); err != nil {
		return nil, err
	}
	path := fmt.Sprintf("%s/dca?an_exercicio=%d&id_ente=%d", prefix, year, entityCode)
	return mapRows(ctx, c, withAnnex(path, annex), toDca)
}
