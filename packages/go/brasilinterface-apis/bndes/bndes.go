// Package bndes reads public dataset metadata from the BNDES CKAN v3 open data catalog (bndes.R1 to R8).
package bndes

import (
	"context"
	"encoding/json"
	"net/url"
	"strconv"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	fnSearch = "bndes.searchDatasets"
	fnGet    = "bndes.getDataset"
	baseHost = "https://dadosabertos.bndes.gov.br"
	pageSize = 20
	maxPage  = (1<<53 - 1) / pageSize
	jsonNull = "null"
)

// DatasetSearchQuery holds the parameters for SearchDatasets (bndes.R1).
type DatasetSearchQuery struct {
	Query string
	Page  *int64
}

// DatasetSummary is one item returned by SearchDatasets (bndes.R4).
type DatasetSummary struct {
	ID            string  `json:"id"`
	Name          string  `json:"name"`
	Title         string  `json:"title"`
	Notes         *string `json:"notes"`
	Link          *string `json:"link"`
	Organization  *string `json:"organization"`
	ModifiedAt    *string `json:"modifiedAt"`
	ResourceCount int64   `json:"resourceCount"`
}

// DatasetPage is one page of dataset search results (bndes.R4).
type DatasetPage struct {
	Items   []DatasetSummary `json:"items"`
	HasMore bool             `json:"hasMore"`
}

// DatasetResource is one resource inside a Dataset (bndes.R5).
type DatasetResource struct {
	ID           string  `json:"id"`
	Name         string  `json:"name"`
	Format       string  `json:"format"`
	ResourceLink *string `json:"resourceLink"`
	Description  *string `json:"description"`
	Size         *int64  `json:"size"`
	LastModified *string `json:"lastModified"`
}

// Dataset is the full metadata returned by GetDataset (bndes.R5).
type Dataset struct {
	ID           string            `json:"id"`
	Name         string            `json:"name"`
	Title        string            `json:"title"`
	Notes        *string           `json:"notes"`
	Link         *string           `json:"link"`
	Organization *string           `json:"organization"`
	LicenseTitle *string           `json:"licenseTitle"`
	ModifiedAt   *string           `json:"modifiedAt"`
	Tags         []string          `json:"tags"`
	Resources    []DatasetResource `json:"resources"`
}

// SearchDatasets searches public datasets in the BNDES CKAN v3 catalog with fixed page size 20 (bndes.R1, R3, R4).
func SearchDatasets(ctx context.Context, query DatasetSearchQuery, opts ...apis.Option) (DatasetPage, error) {
	c, err := client.New(ctx, fnSearch, baseHost, opts)
	if err != nil {
		return DatasetPage{}, err
	}
	text, err := cleanText(fnSearch, "query", "bndes.R1", query.Query, apis.KindInvalidArgument)
	if err != nil {
		return DatasetPage{}, err
	}
	page := int64(1)
	if query.Page != nil {
		page = *query.Page
	}
	if page < 1 || page > maxPage {
		return DatasetPage{}, client.Refuse(fnSearch, apis.KindInvalidArgument, "page", "bndes.R1",
			"page must be between 1 and 450359962737049")
	}
	start := (page - 1) * pageSize
	path := "/api/3/action/package_search?q=" + encodeValue(text) +
		"&rows=" + strconv.Itoa(pageSize) + "&start=" + strconv.FormatInt(start, 10)
	reply, err := c.Get(ctx, path)
	if err != nil {
		return DatasetPage{}, err
	}
	if reply.NotFound {
		return DatasetPage{}, c.Error(apis.KindNotFound, "C-ERR-2", "HTTP 404")
	}
	return parsePage(c, reply.Body, start)
}

// GetDataset fetches metadata and resources for a BNDES dataset by slug or UUID (bndes.R2, R3, R5).
// It returns (nil, nil) on HTTP 404.
func GetDataset(ctx context.Context, name string, opts ...apis.Option) (*Dataset, error) {
	c, err := client.New(ctx, fnGet, baseHost, opts)
	if err != nil {
		return nil, err
	}
	text, err := cleanText(fnGet, "name", "bndes.R2", name, apis.KindInvalidInput)
	if err != nil {
		return nil, err
	}
	reply, err := c.Get(ctx, "/api/3/action/package_show?id="+encodeValue(text))
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		var missing *Dataset
		return missing, nil
	}
	return parseDataset(c, reply.Body)
}

func encodeValue(text string) string {
	return strings.ReplaceAll(url.QueryEscape(text), "+", "%20")
}

func cleanText(fn, field, rule, value string, notTextKind apis.Kind) (string, error) {
	if client.OverCap(value) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, field, rule, field+" is over 256 code points")
	}
	if !utf8.ValidString(value) {
		return "", client.Refuse(fn, notTextKind, field, rule, field+" is not valid text")
	}
	trimmed := client.Trim(value)
	if trimmed == "" {
		return "", client.Refuse(fn, apis.KindInvalidArgument, field, rule, field+" is empty")
	}
	return trimmed, nil
}

type rawEnvelope struct {
	Success json.RawMessage `json:"success"`
	Result  json.RawMessage `json:"result"`
}

func decodeResult(c *client.Client, body []byte) (json.RawMessage, error) {
	var env rawEnvelope
	if err := c.Decode(body, &env); err != nil {
		return nil, err
	}
	if string(env.Success) != "true" || len(env.Result) == 0 || env.Result[0] != '{' {
		return nil, c.Shape()
	}
	return env.Result, nil
}

type rawSearchResult struct {
	Count   json.RawMessage `json:"count"`
	Results []rawSummary    `json:"results"`
}

type rawSummary struct {
	ID            json.RawMessage `json:"id"`
	Name          json.RawMessage `json:"name"`
	Title         json.RawMessage `json:"title"`
	Notes         json.RawMessage `json:"notes"`
	URL           json.RawMessage `json:"url"`
	Organization  json.RawMessage `json:"organization"`
	Modified      json.RawMessage `json:"metadata_modified"`
	ResourceCount json.RawMessage `json:"num_resources"`
}

type rawResource struct {
	ID           json.RawMessage `json:"id"`
	Name         json.RawMessage `json:"name"`
	Format       json.RawMessage `json:"format"`
	URL          json.RawMessage `json:"url"`
	Description  json.RawMessage `json:"description"`
	Size         json.RawMessage `json:"size"`
	LastModified json.RawMessage `json:"last_modified"`
}

type rawDataset struct {
	ID           json.RawMessage `json:"id"`
	Name         json.RawMessage `json:"name"`
	Title        json.RawMessage `json:"title"`
	Notes        json.RawMessage `json:"notes"`
	URL          json.RawMessage `json:"url"`
	Organization json.RawMessage `json:"organization"`
	LicenseTitle json.RawMessage `json:"license_title"`
	Modified     json.RawMessage `json:"metadata_modified"`
	Tags         []rawTag        `json:"tags"`
	Resources    []rawResource   `json:"resources"`
}

type rawTag struct {
	Name json.RawMessage `json:"name"`
}

func parsePage(c *client.Client, body []byte, start int64) (DatasetPage, error) {
	result, err := decodeResult(c, body)
	if err != nil {
		return DatasetPage{}, err
	}
	var raw rawSearchResult
	if err := strictjson.Unmarshal(result, &raw); err != nil || raw.Results == nil {
		return DatasetPage{}, c.Shape()
	}
	count, ok := jsonnum.Count(raw.Count)
	if !ok {
		return DatasetPage{}, c.Shape()
	}
	items := make([]DatasetSummary, 0, len(raw.Results))
	for i := range raw.Results {
		item, valid := summaryOf(&raw.Results[i])
		if !valid {
			return DatasetPage{}, c.Shape()
		}
		items = append(items, item)
	}
	return DatasetPage{Items: items, HasMore: start+int64(len(items)) < count}, nil
}

func parseDataset(c *client.Client, body []byte) (*Dataset, error) {
	result, err := decodeResult(c, body)
	if err != nil {
		return nil, err
	}
	var raw rawDataset
	if err := strictjson.Unmarshal(result, &raw); err != nil || raw.Tags == nil || raw.Resources == nil {
		return nil, c.Shape()
	}
	r := reader{ok: true}
	tags := make([]string, 0, len(raw.Tags))
	for i := range raw.Tags {
		tags = append(tags, r.text(raw.Tags[i].Name))
	}
	resources := make([]DatasetResource, 0, len(raw.Resources))
	for i := range raw.Resources {
		res := resourceOf(&r, &raw.Resources[i])
		resources = append(resources, res)
	}
	ds := &Dataset{
		ID:           r.text(raw.ID),
		Name:         r.text(raw.Name),
		Title:        r.text(raw.Title),
		Notes:        r.optText(raw.Notes),
		Link:         r.optLink(raw.URL),
		Organization: r.orgTitle(raw.Organization),
		LicenseTitle: r.optText(raw.LicenseTitle),
		ModifiedAt:   r.optText(raw.Modified),
		Tags:         tags,
		Resources:    resources,
	}
	if !r.ok {
		return nil, c.Shape()
	}
	return ds, nil
}

func summaryOf(raw *rawSummary) (DatasetSummary, bool) {
	r := reader{ok: true}
	s := DatasetSummary{
		ID:            r.text(raw.ID),
		Name:          r.text(raw.Name),
		Title:         r.text(raw.Title),
		Notes:         r.optText(raw.Notes),
		Link:          r.optLink(raw.URL),
		Organization:  r.orgTitle(raw.Organization),
		ModifiedAt:    r.optText(raw.Modified),
		ResourceCount: r.whole(raw.ResourceCount),
	}
	return s, r.ok
}

func resourceOf(r *reader, raw *rawResource) DatasetResource {
	return DatasetResource{
		ID:           r.text(raw.ID),
		Name:         r.text(raw.Name),
		Format:       r.text(raw.Format),
		ResourceLink: r.optLink(raw.URL),
		Description:  r.optText(raw.Description),
		Size:         r.optWhole(raw.Size),
		LastModified: r.optText(raw.LastModified),
	}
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

func (r *reader) optLink(raw json.RawMessage) *string {
	s := r.optText(raw)
	if s != nil && *s == "" {
		return nil
	}
	return s
}

func (r *reader) orgTitle(raw json.RawMessage) *string {
	if string(raw) == jsonNull {
		return nil
	}
	var org struct {
		Title json.RawMessage `json:"title"`
	}
	if len(raw) == 0 || raw[0] != '{' || strictjson.Unmarshal(raw, &org) != nil {
		r.ok = false
		return nil
	}
	t := r.text(org.Title)
	return &t
}

func (r *reader) whole(raw json.RawMessage) int64 {
	n, ok := jsonnum.Count(raw)
	r.ok = r.ok && ok
	return n
}

func (r *reader) optWhole(raw json.RawMessage) *int64 {
	if string(raw) == jsonNull {
		return nil
	}
	n := r.whole(raw)
	return &n
}
