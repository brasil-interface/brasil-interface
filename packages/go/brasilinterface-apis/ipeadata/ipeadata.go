// Package ipeadata reads public time series metadata and observations from the IPEADATA OData v4 API
// (ipeadata.R1 to R8).
package ipeadata

import (
	"context"
	"encoding/json"
	"math"
	"net/url"
	"regexp"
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
	baseURL   = "https://www.ipeadata.gov.br"
	apiPrefix = "/api/odata4"
	jsonNull  = "null"
	maxExp    = 324
)

var (
	intPattern   = regexp.MustCompile(`^(?:0|-?[1-9]\d*)$`)
	decimalToken = regexp.MustCompile(`^(-?)(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$`)
	datePrefix   = regexp.MustCompile(`^(\d{4}-\d{2}-\d{2})(?:$|T)`)
)

// SeriesMetadata is the metadata record of one IPEADATA series (ipeadata.R3).
type SeriesMetadata struct {
	Code          string  `json:"code"`
	Name          *string `json:"name"`
	Comment       *string `json:"comment"`
	UpdatedAt     *string `json:"updatedAt"`
	Base          *string `json:"base"`
	SourceAcronym *string `json:"sourceAcronym"`
	SourceName    *string `json:"sourceName"`
	SourceUrl     *string `json:"sourceUrl"`
	Frequency     *string `json:"frequency"`
	Unit          *string `json:"unit"`
	Multiplier    *string `json:"multiplier"`
	Status        *string `json:"status"`
	ThemeCode     int64   `json:"themeCode"`
	CountryCode   *string `json:"countryCode"`
	Numeric       *bool   `json:"numeric"`
}

// SeriesValue is one observation of an IPEADATA time series (ipeadata.R4).
type SeriesValue struct {
	Code           string  `json:"code"`
	Date           string  `json:"date"`
	Value          *string `json:"value"`
	TerritoryLevel string  `json:"territoryLevel"`
	TerritoryCode  string  `json:"territoryCode"`
}

type rawMeta struct {
	Code          json.RawMessage `json:"SERCODIGO"`
	Name          json.RawMessage `json:"SERNOME"`
	Comment       json.RawMessage `json:"SERCOMENTARIO"`
	UpdatedAt     json.RawMessage `json:"SERATUALIZACAO"`
	Base          json.RawMessage `json:"BASNOME"`
	SourceAcronym json.RawMessage `json:"FNTSIGLA"`
	SourceName    json.RawMessage `json:"FNTNOME"`
	SourceUrl     json.RawMessage `json:"FNTURL"`
	Frequency     json.RawMessage `json:"PERNOME"`
	Unit          json.RawMessage `json:"UNINOME"`
	Multiplier    json.RawMessage `json:"MULNOME"`
	Status        json.RawMessage `json:"SERSTATUS"`
	ThemeCode     json.RawMessage `json:"TEMCODIGO"`
	CountryCode   json.RawMessage `json:"PAICODIGO"`
	Numeric       json.RawMessage `json:"SERNUMERICA"`
}

type rawValue struct {
	Code           json.RawMessage `json:"SERCODIGO"`
	Date           json.RawMessage `json:"VALDATA"`
	Value          json.RawMessage `json:"VALVALOR"`
	TerritoryLevel json.RawMessage `json:"NIVNOME"`
	TerritoryCode  json.RawMessage `json:"TERCODIGO"`
}

// GetMetadata returns metadata for one IPEADATA series, or nil when not found (ipeadata.R3, R5).
func GetMetadata(ctx context.Context, seriesCode string, opts ...apis.Option) (*SeriesMetadata, error) {
	const fn = "ipeadata.getMetadata"
	c, code, err := prepare(ctx, fn, seriesCode, opts)
	if err != nil {
		return nil, err
	}
	var envelope struct {
		Value []rawMeta `json:"value"`
	}
	if err := fetchEnvelope(ctx, c, apiPrefix+"/Metadados('"+code+"')", &envelope); err != nil {
		return nil, err
	}
	if envelope.Value == nil || len(envelope.Value) > 1 {
		return nil, c.Shape()
	}
	if len(envelope.Value) == 0 {
		var none *SeriesMetadata
		return none, nil
	}
	m, ok := metadataOf(&envelope.Value[0])
	if !ok {
		return nil, c.Shape()
	}
	return &m, nil
}

// GetValues returns every observation for one IPEADATA series in service order (ipeadata.R4, R5).
func GetValues(ctx context.Context, seriesCode string, opts ...apis.Option) ([]SeriesValue, error) {
	const fn = "ipeadata.getValues"
	c, code, err := prepare(ctx, fn, seriesCode, opts)
	if err != nil {
		return nil, err
	}
	var envelope struct {
		Value []rawValue `json:"value"`
	}
	if err := fetchEnvelope(ctx, c, apiPrefix+"/ValoresSerie(SERCODIGO='"+code+"')", &envelope); err != nil {
		return nil, err
	}
	if envelope.Value == nil {
		return nil, c.Shape()
	}
	return decodeValues(c, envelope.Value)
}

func prepare(ctx context.Context, fn, seriesCode string, opts []apis.Option) (*client.Client, string, error) {
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, "", err
	}
	code, err := seriesCodeOf(fn, seriesCode)
	if err != nil {
		return nil, "", err
	}
	return c, encodeLiteral(code), nil
}

func fetchEnvelope(ctx context.Context, c *client.Client, path string, dst any) error {
	reply, err := c.Get(ctx, path)
	if err != nil {
		return err
	}
	if reply.NotFound {
		return c.Error(apis.KindNotFound, "ipeadata.R6", "HTTP 404")
	}
	return c.Decode(reply.Body, dst)
}

func decodeValues(c *client.Client, rows []rawValue) ([]SeriesValue, error) {
	out := make([]SeriesValue, 0, len(rows))
	for i := range rows {
		v, ok := valueOf(&rows[i])
		if !ok {
			return nil, c.Shape()
		}
		out = append(out, v)
	}
	return out, nil
}

func seriesCodeOf(fn, value string) (string, error) {
	if client.OverCap(value) {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "seriesCode", "ipeadata.R1",
			"seriesCode is over 256 code points")
	}
	if !utf8.ValidString(value) {
		return "", client.Refuse(fn, apis.KindInvalidInput, "seriesCode", "ipeadata.R1",
			"seriesCode is not valid text")
	}
	trimmed := client.Trim(value)
	if trimmed == "" {
		return "", client.Refuse(fn, apis.KindInvalidArgument, "seriesCode", "ipeadata.R1",
			"seriesCode is empty")
	}
	return trimmed, nil
}

func encodeLiteral(text string) string {
	return strings.ReplaceAll(url.QueryEscape(strings.ReplaceAll(text, "'", "''")), "+", "%20")
}

func metadataOf(raw *rawMeta) (SeriesMetadata, bool) {
	r := reader{ok: true}
	m := SeriesMetadata{
		Code:          r.text(raw.Code),
		Name:          r.optText(raw.Name),
		Comment:       r.optText(raw.Comment),
		UpdatedAt:     r.optText(raw.UpdatedAt),
		Base:          r.optText(raw.Base),
		SourceAcronym: r.optText(raw.SourceAcronym),
		SourceName:    r.optText(raw.SourceName),
		SourceUrl:     r.optText(raw.SourceUrl),
		Frequency:     r.optText(raw.Frequency),
		Unit:          r.optText(raw.Unit),
		Multiplier:    r.optText(raw.Multiplier),
		Status:        r.optText(raw.Status),
		ThemeCode:     r.int32Field(raw.ThemeCode),
		CountryCode:   r.optText(raw.CountryCode),
		Numeric:       r.optBool(raw.Numeric),
	}
	return m, r.ok
}

func valueOf(raw *rawValue) (SeriesValue, bool) {
	r := reader{ok: true}
	v := SeriesValue{
		Code:           r.text(raw.Code),
		Date:           r.datePrefix(raw.Date),
		Value:          r.plainDecimal(raw.Value),
		TerritoryLevel: r.text(raw.TerritoryLevel),
		TerritoryCode:  r.text(raw.TerritoryCode),
	}
	return v, r.ok
}

type reader struct{ ok bool }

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

func (r *reader) optBool(raw json.RawMessage) *bool {
	if string(raw) == jsonNull {
		return nil
	}
	var b bool
	ok := (string(raw) == "true" || string(raw) == "false") && strictjson.Unmarshal(raw, &b) == nil
	r.ok = r.ok && ok
	return &b
}

func (r *reader) int32Field(raw json.RawMessage) int64 {
	text, ok := jsonnum.Short(raw)
	if !ok || !intPattern.MatchString(text) {
		r.ok = false
		return 0
	}
	n, err := strconv.ParseInt(text, 10, 64)
	if err != nil || n < math.MinInt32 || n > math.MaxInt32 {
		r.ok = false
		return 0
	}
	return n
}

func (r *reader) datePrefix(raw json.RawMessage) string {
	s := r.text(raw)
	m := datePrefix.FindStringSubmatch(s)
	if m == nil {
		r.ok = false
		return ""
	}
	_, ok := calendar.ParseISO(m[1])
	r.ok = r.ok && ok
	return m[1]
}

func (r *reader) plainDecimal(raw json.RawMessage) *string {
	if string(raw) == jsonNull {
		return nil
	}
	m := decimalToken.FindStringSubmatch(string(raw))
	if m == nil {
		r.ok = false
		return nil
	}
	exp, ok := parseExp(m[4])
	if !ok {
		r.ok = false
		return nil
	}
	out := trimExpanded(expandDigits(m[2], m[3], exp))
	if out != "0" {
		out = m[1] + out
	}
	return &out
}

func parseExp(raw string) (int, bool) {
	if raw == "" {
		return 0, true
	}
	parsed, err := strconv.Atoi(raw)
	return parsed, err == nil && parsed <= maxExp && parsed >= -maxExp
}

func expandDigits(intPart, fracPart string, exp int) string {
	digits := intPart + fracPart
	point := len(intPart) + exp
	switch {
	case point <= 0:
		return "0." + strings.Repeat("0", -point) + digits
	case point >= len(digits):
		return digits + strings.Repeat("0", point-len(digits))
	default:
		return digits[:point] + "." + digits[point:]
	}
}

func trimExpanded(out string) string {
	dot := strings.IndexByte(out, '.')
	if dot < 0 {
		head := strings.TrimLeft(out, "0")
		if head == "" {
			return "0"
		}
		return head
	}
	head := strings.TrimLeft(out[:dot], "0")
	if head == "" {
		head = "0"
	}
	tail := strings.TrimRight(out[dot+1:], "0")
	if tail == "" {
		return head
	}
	return head + "." + tail
}
