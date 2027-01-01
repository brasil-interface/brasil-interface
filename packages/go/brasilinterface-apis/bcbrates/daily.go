package bcbrates

import (
	"context"
	"encoding/json"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const periodsPath = periodRoute + "?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json"

// DailyRatesQuery holds the inputs for ListDailyRates (bcbRates.R2, R3, R9).
type DailyRatesQuery struct {
	StartDate string  `json:"startDate"`
	Segment   *string `json:"segment,omitempty"`
	Modality  *string `json:"modality,omitempty"`
	Page      *int64  `json:"page,omitempty"`
}

// DailyRate is one daily average interest rate row (tipoModalidade = 'D', not a credit offer).
type DailyRate struct {
	StartDate    string `json:"startDate"`
	EndDate      string `json:"endDate"`
	Segment      string `json:"segment"`
	Modality     string `json:"modality"`
	Position     int64  `json:"position"`
	Institution  string `json:"institution"`
	CNPJ8        string `json:"cnpj8"`
	RatePerMonth string `json:"ratePerMonth"`
	RatePerYear  string `json:"ratePerYear"`
}

// DailyRatePage holds up to 100 daily rows and whether another page exists.
type DailyRatePage struct {
	Items   []DailyRate `json:"items"`
	HasMore bool        `json:"hasMore"`
}

// DailyPeriod is one available daily period from ConsultaDatas (newest first).
type DailyPeriod struct {
	StartDate string `json:"startDate"`
	EndDate   string `json:"endDate"`
}

type rawDailyRow struct {
	StartDate    json.RawMessage `json:"InicioPeriodo"`
	EndDate      json.RawMessage `json:"FimPeriodo"`
	Segment      json.RawMessage `json:"Segmento"`
	Modality     json.RawMessage `json:"Modalidade"`
	Position     json.RawMessage `json:"Posicao"`
	Institution  json.RawMessage `json:"InstituicaoFinanceira"`
	CNPJ8        json.RawMessage `json:"cnpj8"`
	RatePerMonth json.RawMessage `json:"TaxaJurosAoMes"`
	RatePerYear  json.RawMessage `json:"TaxaJurosAoAno"`
}

type rawPeriodRow struct {
	StartDate json.RawMessage `json:"inicioPeriodo"`
	EndDate   json.RawMessage `json:"fimPeriodo"`
}

type dailyParams struct {
	startDate string
	segment   string
	modality  string
	page      int64
}

func parseDailyRow(raw json.RawMessage) (DailyRate, bool) {
	var row rawDailyRow
	if len(raw) == 0 || raw[0] != '{' || strictjson.Unmarshal(raw, &row) != nil {
		return DailyRate{}, false
	}
	r := reader{ok: true}
	out := DailyRate{
		StartDate: r.text(row.StartDate), EndDate: r.text(row.EndDate), Segment: r.text(row.Segment),
		Modality: r.text(row.Modality), Position: r.count(row.Position), Institution: r.text(row.Institution),
		CNPJ8: r.text(row.CNPJ8), RatePerMonth: r.decimal(row.RatePerMonth), RatePerYear: r.decimal(row.RatePerYear),
	}
	return out, r.ok
}

func parseDailyRows(c *client.Client, values []json.RawMessage) (DailyRatePage, error) {
	items := make([]DailyRate, 0, len(values))
	for _, raw := range values {
		row, ok := parseDailyRow(raw)
		if !ok {
			return DailyRatePage{}, c.Shape()
		}
		items = append(items, row)
	}
	hasMore := len(items) > pageSize
	if hasMore {
		items = items[:pageSize]
	}
	return DailyRatePage{Items: items, HasMore: hasMore}, nil
}

func parseDailyQuery(q DailyRatesQuery) (dailyParams, error) {
	sd, err := checkText(fnDaily, "startDate", ruleR9, q.StartDate)
	if err != nil {
		return dailyParams{}, err
	}
	if _, ok := calendar.ParseISO(sd); !ok {
		msg := "startDate must be a real YYYY-MM-DD"
		return dailyParams{}, client.Refuse(fnDaily, apis.KindInvalidArgument, "startDate", ruleR9, msg)
	}
	seg, err := checkOptText(fnDaily, "segment", ruleR9, q.Segment)
	if err != nil {
		return dailyParams{}, err
	}
	mod, err := checkOptText(fnDaily, "modality", ruleR2, q.Modality)
	if err != nil {
		return dailyParams{}, err
	}
	page, err := checkPage(fnDaily, q.Page)
	return dailyParams{startDate: sd, segment: seg, modality: mod, page: page}, err
}

func dailyPath(p dailyParams) string {
	filter := "InicioPeriodo%20eq%20%27" + odataLiteral(p.startDate) + "%27"
	if p.segment != "" {
		filter += "%20and%20Segmento%20eq%20%27" + odataLiteral(p.segment) + "%27"
	}
	if p.modality != "" {
		filter += "%20and%20Modalidade%20eq%20%27" + odataLiteral(p.modality) + "%27"
	}
	return pagePath(dailyRoute, filter, p.page)
}

func parsePeriodRows(c *client.Client, values []json.RawMessage) ([]DailyPeriod, error) {
	out := make([]DailyPeriod, 0, len(values))
	for _, raw := range values {
		var row rawPeriodRow
		if len(raw) == 0 || raw[0] != '{' || strictjson.Unmarshal(raw, &row) != nil {
			return nil, c.Shape()
		}
		r := reader{ok: true}
		p := DailyPeriod{StartDate: r.text(row.StartDate), EndDate: r.text(row.EndDate)}
		if !r.ok {
			return nil, c.Shape()
		}
		out = append(out, p)
	}
	return out, nil
}

// ListDailyRates returns one page of up to 100 daily average interest rates (not a credit offer).
func ListDailyRates(ctx context.Context, query DailyRatesQuery, opts ...apis.Option) (DailyRatePage, error) {
	c, err := client.New(ctx, fnDaily, baseURL, opts)
	if err != nil {
		return DailyRatePage{}, err
	}
	p, err := parseDailyQuery(query)
	if err != nil {
		return DailyRatePage{}, err
	}
	values, err := fetchValues(ctx, c, dailyPath(p))
	if err != nil {
		return DailyRatePage{}, err
	}
	return parseDailyRows(c, values)
}

// ListDailyPeriods returns available daily periods from ConsultaDatas (newest first).
func ListDailyPeriods(ctx context.Context, opts ...apis.Option) ([]DailyPeriod, error) {
	c, err := client.New(ctx, fnPeriods, baseURL, opts)
	if err != nil {
		return nil, err
	}
	values, err := fetchValues(ctx, c, periodsPath)
	if err != nil {
		return nil, err
	}
	return parsePeriodRows(c, values)
}
