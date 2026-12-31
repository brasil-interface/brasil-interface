// Package bcbrates reads interest rates from the BCB Olinda taxaJuros v2 service (bcbRates.R1 to R11).
// Rates are historical weighted-average effective rates per institution, not a credit offer.
package bcbrates

import (
	"context"
	"encoding/json"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	fnHome      = "bcbRates.listHomeLoanRates"
	fnDaily     = "bcbRates.listDailyRates"
	fnPeriods   = "bcbRates.listDailyPeriods"
	baseURL     = "https://olinda.bcb.gov.br"
	homeRoute   = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes"
	dailyRoute  = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo"
	periodRoute = "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas"
	pageSize    = 100
	maxPage     = 10_000_000
	ruleR1      = "bcbRates.R1"
	ruleR2      = "bcbRates.R2"
	ruleR3      = "bcbRates.R3"
	ruleR6      = "bcbRates.R6"
	ruleR9      = "bcbRates.R9"
)

// HomeLoanRatesQuery holds the inputs for ListHomeLoanRates (bcbRates.R1 to R3).
type HomeLoanRatesQuery struct {
	YearMonth string  `json:"yearMonth"`
	Modality  *string `json:"modality,omitempty"`
	Page      *int64  `json:"page,omitempty"`
}

// HomeLoanRate is one monthly home-loan average rate row (tipoModalidade = 'M', not a credit offer).
type HomeLoanRate struct {
	YearMonth    string `json:"yearMonth"`
	MonthLabel   string `json:"monthLabel"`
	Modality     string `json:"modality"`
	Position     int64  `json:"position"`
	Institution  string `json:"institution"`
	CNPJ8        string `json:"cnpj8"`
	RatePerMonth string `json:"ratePerMonth"`
	RatePerYear  string `json:"ratePerYear"`
}

// HomeLoanRatePage holds up to 100 rows and whether another page exists.
type HomeLoanRatePage struct {
	Items   []HomeLoanRate `json:"items"`
	HasMore bool           `json:"hasMore"`
}

type rawHomeRow struct {
	YearMonth    json.RawMessage `json:"anoMes"`
	MonthLabel   json.RawMessage `json:"Mes"`
	Modality     json.RawMessage `json:"Modalidade"`
	Position     json.RawMessage `json:"Posicao"`
	Institution  json.RawMessage `json:"InstituicaoFinanceira"`
	CNPJ8        json.RawMessage `json:"cnpj8"`
	RatePerMonth json.RawMessage `json:"TaxaJurosAoMes"`
	RatePerYear  json.RawMessage `json:"TaxaJurosAoAno"`
}

type homeParams struct {
	yearMonth string
	modality  string
	page      int64
}

func checkText(fn, field, rule, value string) (string, error) {
	if client.OverCap(value) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, field, rule, field+" is over 256 code points")
	}
	if !utf8.ValidString(value) {
		return "", client.Refuse(fn, apis.KindInvalidInput, field, rule, field+" is not valid text")
	}
	text := client.Trim(value)
	if text == "" {
		return "", client.Refuse(fn, apis.KindInvalidArgument, field, rule, field+" is empty")
	}
	return text, nil
}

func checkOptText(fn, field, rule string, value *string) (string, error) {
	if value == nil {
		return "", nil
	}
	return checkText(fn, field, rule, *value)
}

func checkPage(fn string, raw *int64) (int64, error) {
	if raw == nil {
		return 1, nil
	}
	if *raw < 1 || *raw > maxPage {
		return 0, client.Refuse(fn, apis.KindInvalidArgument, "page", ruleR3, "page must be between 1 and 10000000")
	}
	return *raw, nil
}

func isYearMonth(s string) bool {
	if len(s) != 7 {
		return false
	}
	_, err := time.Parse("2006-01", s)
	return err == nil
}

func odataLiteral(value string) string {
	return strings.ReplaceAll(url.QueryEscape(strings.ReplaceAll(value, "'", "''")), "+", "%20")
}

func pagePath(route, filter string, page int64) string {
	skip := strconv.FormatInt((page-1)*pageSize, 10)
	return route + "?$filter=" + filter + "&$top=" + strconv.Itoa(pageSize+1) + "&$skip=" + skip + "&$format=json"
}

func fetchValues(ctx context.Context, c *client.Client, path string) ([]json.RawMessage, error) {
	reply, err := c.Get(ctx, path)
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, ruleR6, "HTTP 404")
	}
	var env struct {
		Value []json.RawMessage `json:"value"`
	}
	if err := c.Decode(reply.Body, &env); err != nil {
		return nil, err
	}
	if env.Value == nil {
		return nil, c.Shape()
	}
	return env.Value, nil
}

type reader struct{ ok bool }

func (r *reader) text(raw json.RawMessage) string {
	var s string
	ok := len(raw) > 0 && raw[0] == '"' && strictjson.Unmarshal(raw, &s) == nil
	r.ok = r.ok && ok
	return s
}

func (r *reader) decimal(raw json.RawMessage) string {
	text, ok := jsonnum.Short(raw)
	r.ok = r.ok && ok
	return text
}

func (r *reader) count(raw json.RawMessage) int64 {
	n, ok := jsonnum.Count(raw)
	r.ok = r.ok && ok
	return n
}

func parseHomeRow(raw json.RawMessage) (HomeLoanRate, bool) {
	var row rawHomeRow
	if len(raw) == 0 || raw[0] != '{' || strictjson.Unmarshal(raw, &row) != nil {
		return HomeLoanRate{}, false
	}
	r := reader{ok: true}
	out := HomeLoanRate{
		YearMonth: r.text(row.YearMonth), MonthLabel: r.text(row.MonthLabel), Modality: r.text(row.Modality),
		Position: r.count(row.Position), Institution: r.text(row.Institution), CNPJ8: r.text(row.CNPJ8),
		RatePerMonth: r.decimal(row.RatePerMonth), RatePerYear: r.decimal(row.RatePerYear),
	}
	return out, r.ok
}

func parseHomeRows(c *client.Client, values []json.RawMessage) (HomeLoanRatePage, error) {
	items := make([]HomeLoanRate, 0, len(values))
	for _, raw := range values {
		row, ok := parseHomeRow(raw)
		if !ok {
			return HomeLoanRatePage{}, c.Shape()
		}
		items = append(items, row)
	}
	hasMore := len(items) > pageSize
	if hasMore {
		items = items[:pageSize]
	}
	return HomeLoanRatePage{Items: items, HasMore: hasMore}, nil
}

func parseHomeQuery(q HomeLoanRatesQuery) (homeParams, error) {
	ym, err := checkText(fnHome, "yearMonth", ruleR1, q.YearMonth)
	if err != nil {
		return homeParams{}, err
	}
	if !isYearMonth(ym) {
		msg := "yearMonth must match YYYY-MM"
		return homeParams{}, client.Refuse(fnHome, apis.KindInvalidArgument, "yearMonth", ruleR1, msg)
	}
	mod, err := checkOptText(fnHome, "modality", ruleR2, q.Modality)
	if err != nil {
		return homeParams{}, err
	}
	page, err := checkPage(fnHome, q.Page)
	return homeParams{yearMonth: ym, modality: mod, page: page}, err
}

func homePath(p homeParams) string {
	filter := "anoMes%20eq%20%27" + odataLiteral(p.yearMonth) + "%27"
	if p.modality != "" {
		filter += "%20and%20Modalidade%20eq%20%27" + odataLiteral(p.modality) + "%27"
	}
	return pagePath(homeRoute, filter, p.page)
}

// ListHomeLoanRates returns one page of up to 100 monthly home-loan average rates (not a credit offer).
func ListHomeLoanRates(ctx context.Context, query HomeLoanRatesQuery, opts ...apis.Option) (HomeLoanRatePage, error) {
	c, err := client.New(ctx, fnHome, baseURL, opts)
	if err != nil {
		return HomeLoanRatePage{}, err
	}
	p, err := parseHomeQuery(query)
	if err != nil {
		return HomeLoanRatePage{}, err
	}
	values, err := fetchValues(ctx, c, homePath(p))
	if err != nil {
		return HomeLoanRatePage{}, err
	}
	return parseHomeRows(c, values)
}
