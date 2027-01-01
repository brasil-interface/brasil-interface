// Package aneel reads activated tariff flags and public dataset metadata from the ANEEL CKAN v3 API
// (aneel.R1 to R9).
package aneel

import (
	"context"
	"encoding/json"
	"net/url"
	"strconv"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	flagsFn         = "aneel.listTariffFlags"
	datasetsFn      = "aneel.searchDatasets"
	baseURL         = "https://dadosabertos.aneel.gov.br"
	resourceID      = "0591b8f6-fe54-437b-b72b-1aa2efd46e42"
	flagPageSize    = 50
	datasetPageSize = 20
	maxPage         = 1_000_000
	jsonNull        = "null"
)

// TariffFlag is one activated electricity tariff flag record (aneel.R3). AdditionalValue is preserved verbatim.
type TariffFlag struct {
	ID              int64  `json:"id"`
	GeneratedDate   string `json:"generatedDate"`
	CompetenceDate  string `json:"competenceDate"`
	FlagName        string `json:"flagName"`
	AdditionalValue string `json:"additionalValue"`
}

// TariffFlagPage is one page of tariff flags (aneel.R3).
type TariffFlagPage struct {
	Items   []TariffFlag `json:"items"`
	HasMore bool         `json:"hasMore"`
}

// DatasetSearchQuery is the search input record for SearchDatasets (aneel.R4). A nil Page defaults to 1.
type DatasetSearchQuery struct {
	Query string
	Page  *int64
}

// DatasetSummary is one public ANEEL dataset summary (aneel.R6).
type DatasetSummary struct {
	ID            string  `json:"id"`
	Name          string  `json:"name"`
	Title         string  `json:"title"`
	Notes         *string `json:"notes"`
	Organization  *string `json:"organization"`
	ResourceCount int64   `json:"resourceCount"`
	ModifiedAt    *string `json:"modifiedAt"`
	LicenseTitle  *string `json:"licenseTitle"`
}

// DatasetPage is one page of dataset summaries (aneel.R6).
type DatasetPage struct {
	Items   []DatasetSummary `json:"items"`
	HasMore bool             `json:"hasMore"`
}

type rawFlag struct {
	ID              json.RawMessage `json:"_id"`
	GeneratedDate   json.RawMessage `json:"DatGeracaoConjuntoDados"`
	CompetenceDate  json.RawMessage `json:"DatCompetencia"`
	FlagName        json.RawMessage `json:"NomBandeiraAcionada"`
	AdditionalValue json.RawMessage `json:"VlrAdicionalBandeira"`
}

type rawDataset struct {
	ID            json.RawMessage `json:"id"`
	Name          json.RawMessage `json:"name"`
	Title         json.RawMessage `json:"title"`
	Notes         json.RawMessage `json:"notes"`
	Organization  json.RawMessage `json:"organization"`
	ResourceCount json.RawMessage `json:"num_resources"`
	ModifiedAt    json.RawMessage `json:"metadata_modified"`
	LicenseTitle  json.RawMessage `json:"license_title"`
}

// ListTariffFlags returns one page of ANEEL activated electricity tariff flags (50 records per page).
func ListTariffFlags(ctx context.Context, page int64, opts ...apis.Option) (TariffFlagPage, error) {
	c, err := client.New(ctx, flagsFn, baseURL, opts)
	if err != nil {
		return TariffFlagPage{}, err
	}
	if err := checkPage(flagsFn, page); err != nil {
		return TariffFlagPage{}, err
	}
	offset := (page - 1) * flagPageSize
	route := "/api/3/action/datastore_search?resource_id=" + resourceID +
		"&limit=" + strconv.Itoa(flagPageSize) + "&offset=" + strconv.FormatInt(offset, 10)
	reply, err := c.Get(ctx, route)
	if err != nil {
		return TariffFlagPage{}, err
	}
	if reply.NotFound {
		return TariffFlagPage{}, c.Error(apis.KindNotFound, "aneel.R7", "HTTP 404")
	}
	return flagsPageOf(c, reply.Body, offset)
}

// SearchDatasets searches public ANEEL datasets by text (20 results per page).
func SearchDatasets(ctx context.Context, query DatasetSearchQuery, opts ...apis.Option) (DatasetPage, error) {
	c, err := client.New(ctx, datasetsFn, baseURL, opts)
	if err != nil {
		return DatasetPage{}, err
	}
	text, err := queryTextOf(query.Query)
	if err != nil {
		return DatasetPage{}, err
	}
	page := int64(1)
	if query.Page != nil {
		if err := checkPage(datasetsFn, *query.Page); err != nil {
			return DatasetPage{}, err
		}
		page = *query.Page
	}
	start := (page - 1) * datasetPageSize
	encoded := strings.ReplaceAll(url.QueryEscape(text), "+", "%20")
	route := "/api/3/action/package_search?q=" + encoded +
		"&rows=" + strconv.Itoa(datasetPageSize) + "&start=" + strconv.FormatInt(start, 10)
	reply, err := c.Get(ctx, route)
	if err != nil {
		return DatasetPage{}, err
	}
	if reply.NotFound {
		return DatasetPage{}, c.Error(apis.KindNotFound, "aneel.R7", "HTTP 404")
	}
	return datasetsPageOf(c, reply.Body, start)
}

func checkPage(fn string, page int64) error {
	if page < 1 || page > maxPage {
		return client.Refuse(fn, apis.KindInvalidArgument, "page", "aneel.R1",
			"page must be an integer from 1 to 1000000")
	}
	return nil
}

func queryTextOf(value string) (string, error) {
	if client.OverCap(value) {
		return "", client.Refuse(datasetsFn, apis.KindInvalidArgument, "query", "aneel.R4",
			"query is over 256 code points")
	}
	if !utf8.ValidString(value) {
		return "", client.Refuse(datasetsFn, apis.KindInvalidInput, "query", "aneel.R4",
			"query is not valid text")
	}
	text := client.Trim(value)
	if text == "" {
		return "", client.Refuse(datasetsFn, apis.KindInvalidArgument, "query", "aneel.R4",
			"query is empty")
	}
	return text, nil
}

func decodeEnvelope(c *client.Client, body []byte) (map[string]json.RawMessage, error) {
	var env struct {
		Success json.RawMessage `json:"success"`
		Result  json.RawMessage `json:"result"`
	}
	if err := c.Decode(body, &env); err != nil {
		return nil, err
	}
	if string(env.Success) != "true" {
		return nil, c.Shape()
	}
	var result map[string]json.RawMessage
	if len(env.Result) == 0 || env.Result[0] != '{' || strictjson.Unmarshal(env.Result, &result) != nil {
		return nil, c.Shape()
	}
	return result, nil
}

func decodePage[Raw, Item any](
	c *client.Client,
	body []byte,
	countKey, listKey string,
	offset int64,
	convert func(*Raw) (Item, bool),
) (items []Item, hasMore bool, err error) {
	result, err := decodeEnvelope(c, body)
	if err != nil {
		return nil, false, err
	}
	total, ok := jsonnum.Count(result[countKey])
	if !ok {
		return nil, false, c.Shape()
	}
	rawList := result[listKey]
	var rows []Raw
	if len(rawList) == 0 || rawList[0] != '[' || strictjson.Unmarshal(rawList, &rows) != nil {
		return nil, false, c.Shape()
	}
	items = make([]Item, 0, len(rows))
	for i := range rows {
		item, ok := convert(&rows[i])
		if !ok {
			return nil, false, c.Shape()
		}
		items = append(items, item)
	}
	return items, offset+int64(len(items)) < total, nil
}

func flagsPageOf(c *client.Client, body []byte, offset int64) (TariffFlagPage, error) {
	items, hasMore, err := decodePage(c, body, "total", "records", offset, flagOf)
	if err != nil {
		return TariffFlagPage{}, err
	}
	return TariffFlagPage{Items: items, HasMore: hasMore}, nil
}

func datasetsPageOf(c *client.Client, body []byte, start int64) (DatasetPage, error) {
	items, hasMore, err := decodePage(c, body, "count", "results", start, datasetOf)
	if err != nil {
		return DatasetPage{}, err
	}
	return DatasetPage{Items: items, HasMore: hasMore}, nil
}

func flagOf(raw *rawFlag) (TariffFlag, bool) {
	r := reader{ok: true}
	item := TariffFlag{
		ID:              r.count(raw.ID),
		GeneratedDate:   r.date(raw.GeneratedDate),
		CompetenceDate:  r.date(raw.CompetenceDate),
		FlagName:        r.text(raw.FlagName),
		AdditionalValue: r.text(raw.AdditionalValue),
	}
	return item, r.ok
}

func datasetOf(raw *rawDataset) (DatasetSummary, bool) {
	r := reader{ok: true}
	item := DatasetSummary{
		ID:            r.text(raw.ID),
		Name:          r.text(raw.Name),
		Title:         r.text(raw.Title),
		Notes:         r.optText(raw.Notes),
		Organization:  r.orgTitle(raw.Organization),
		ResourceCount: r.count(raw.ResourceCount),
		ModifiedAt:    r.optText(raw.ModifiedAt),
		LicenseTitle:  r.optText(raw.LicenseTitle),
	}
	return item, r.ok
}

type reader struct {
	ok bool
}

func (r *reader) text(raw json.RawMessage) string {
	var s string
	ok := len(raw) > 0 && raw[0] == '"' && strictjson.Unmarshal(raw, &s) == nil
	r.ok = r.ok && ok
	return s
}

func (r *reader) optText(raw json.RawMessage) *string {
	if string(raw) == jsonNull {
		return nil
	}
	s := r.text(raw)
	return &s
}

func (r *reader) date(raw json.RawMessage) string {
	s := r.text(raw)
	_, ok := calendar.ParseISO(s)
	r.ok = r.ok && ok
	return s
}

func (r *reader) count(raw json.RawMessage) int64 {
	n, ok := jsonnum.Count(raw)
	r.ok = r.ok && ok
	return n
}

func (r *reader) orgTitle(raw json.RawMessage) *string {
	if string(raw) == jsonNull {
		return nil
	}
	var obj struct {
		Title json.RawMessage `json:"title"`
	}
	if len(raw) == 0 || raw[0] != '{' || strictjson.Unmarshal(raw, &obj) != nil {
		r.ok = false
		return nil
	}
	return r.optText(obj.Title)
}
