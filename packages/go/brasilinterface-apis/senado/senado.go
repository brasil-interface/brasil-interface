// Package senado reads public senator and legislative matter records from the Senado Federal Open Data API
// (senado.R1 to R10).
package senado

import (
	"context"
	"encoding/json"
	"strconv"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	baseURL  = "https://legis.senado.leg.br"
	maxCode  = 9007199254740991 // 2^53 - 1 (senado.R1, DEC-512)
	jsonNull = "null"
)

// Senator holds a senator's public identification details (senado.R5, senado.R6, DEC-512).
type Senator struct {
	Code     string  `json:"code"`
	Name     string  `json:"name"`
	FullName string  `json:"fullName"`
	Gender   string  `json:"gender"`
	Party    *string `json:"party"`
	Uf       string  `json:"uf"`
	Photo    *string `json:"photo"`
	Page     *string `json:"page"`
	Email    *string `json:"email"`
}

// Matter holds a legislative matter returned by /dadosabertos/processo (senado.R7).
type Matter struct {
	ID             int64   `json:"id"`
	Code           int64   `json:"code"`
	Identification string  `json:"identification"`
	InProgress     bool    `json:"inProgress"`
	DocumentType   *string `json:"documentType"`
	Summary        *string `json:"summary"`
	Author         *string `json:"author"`
	PresentedOn    *string `json:"presentedOn"`
	CurrentStatus  *string `json:"currentStatus"`
	Document       *string `json:"document"`
}

// ListSenators returns the senators currently in office, in the order returned by the API (senado.R2, senado.R5).
func ListSenators(ctx context.Context, opts ...apis.Option) ([]Senator, error) {
	const fn = "senado.listSenators"
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	body, err := fetchBody(ctx, c, "/dadosabertos/senador/lista/atual.json")
	if err != nil {
		return nil, err
	}
	return decodeSenators(c, body)
}

// GetSenator returns a senator's public identification details by numeric code, or nil when absent on HTTP 200
// (senado.R1, senado.R3, senado.R6, DEC-511).
func GetSenator(ctx context.Context, code int64, opts ...apis.Option) (*Senator, error) {
	const fn = "senado.getSenator"
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	if err := checkCode(fn, code); err != nil {
		return nil, err
	}
	body, err := fetchBody(ctx, c, "/dadosabertos/senador/"+strconv.FormatInt(code, 10)+".json")
	if err != nil {
		return nil, err
	}
	raw, err := decodeEntityRaw(c, body, "DetalheParlamentar", "Parlamentar")
	if err != nil {
		return nil, err
	}
	if len(raw) == 0 || string(raw) == jsonNull {
		var none *Senator
		return none, nil
	}
	s, err := senatorOf(c, raw)
	if err != nil {
		return nil, err
	}
	return &s, nil
}

// GetMatter returns a legislative matter by numeric code from /dadosabertos/processo?codigoMateria={code},
// returning nil on [] and upstream on more than 1 row (senado.R1, senado.R4, senado.R7, DEC-511).
func GetMatter(ctx context.Context, code int64, opts ...apis.Option) (*Matter, error) {
	const fn = "senado.getMatter"
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	if err := checkCode(fn, code); err != nil {
		return nil, err
	}
	body, err := fetchBody(ctx, c, "/dadosabertos/processo?codigoMateria="+strconv.FormatInt(code, 10))
	if err != nil {
		return nil, err
	}
	return decodeMatter(c, body)
}

func decodeMatter(c *client.Client, body []byte) (*Matter, error) {
	var rows []json.RawMessage
	if err := c.Decode(body, &rows); err != nil || rows == nil {
		return nil, c.Shape()
	}
	if len(rows) == 0 {
		var none *Matter
		return none, nil
	}
	if len(rows) > 1 {
		return nil, c.Shape()
	}
	m, err := matterOf(c, rows[0])
	if err != nil {
		return nil, err
	}
	return &m, nil
}

func fetchBody(ctx context.Context, c *client.Client, path string) ([]byte, error) {
	reply, err := c.Get(ctx, path)
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, "senado.R8", "HTTP 404")
	}
	return reply.Body, nil
}

func decodeEntityRaw(c *client.Client, body []byte, rootKey, entityKey string) (json.RawMessage, error) {
	var env map[string]json.RawMessage
	if err := c.Decode(body, &env); err != nil {
		return nil, err
	}
	det, err := objectOf(c, env[rootKey])
	if err != nil {
		return nil, err
	}
	return det[entityKey], nil
}

func checkCode(fn string, code int64) error {
	if code < 1 || code > maxCode {
		return client.Refuse(fn, apis.KindInvalidArgument, "code", "senado.R1",
			"code must be an integer from 1 to 2^53 - 1")
	}
	return nil
}

func arrayOf(c *client.Client, raw json.RawMessage) ([]json.RawMessage, error) {
	if len(raw) == 0 || raw[0] != '[' {
		return nil, c.Shape()
	}
	var items []json.RawMessage
	// c.Decode already validated the enclosing JSON document.
	_ = strictjson.Unmarshal(raw, &items)
	return items, nil
}

func decodeSenators(c *client.Client, body []byte) ([]Senator, error) {
	psRaw, err := decodeEntityRaw(c, body, "ListaParlamentarEmExercicio", "Parlamentares")
	if err != nil {
		return nil, err
	}
	ps, err := objectOf(c, psRaw)
	if err != nil {
		return nil, err
	}
	items, err := arrayOf(c, ps["Parlamentar"])
	if err != nil {
		return nil, err
	}
	out := make([]Senator, 0, len(items))
	for _, raw := range items {
		s, err := senatorOf(c, raw)
		if err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, nil
}

type reader struct {
	obj map[string]json.RawMessage
	ok  bool
}

func (r *reader) reqStr(key string) string {
	raw := r.obj[key]
	var s string
	ok := len(raw) > 0 && raw[0] == '"' && strictjson.Unmarshal(raw, &s) == nil
	r.ok = r.ok && ok
	return s
}

func (r *reader) reqInt(key string) int64 {
	raw := r.obj[key]
	if len(raw) == 0 || raw[0] < '1' || raw[0] > '9' {
		r.ok = false
		return 0
	}
	n, err := strconv.ParseInt(string(raw), 10, 64)
	if err != nil || n > maxCode {
		r.ok = false
		return 0
	}
	return n
}

func (r *reader) optStr(key string) *string {
	raw := r.obj[key]
	if len(raw) == 0 || string(raw) == jsonNull {
		return nil
	}
	s := r.reqStr(key)
	return &s
}

func (r *reader) optDate(key string) *string {
	s := r.optStr(key)
	if s == nil {
		return nil
	}
	if _, valid := calendar.ParseISO(*s); !valid {
		r.ok = false
		return nil
	}
	return s
}

func objectOf(c *client.Client, raw json.RawMessage) (map[string]json.RawMessage, error) {
	if len(raw) == 0 || raw[0] != '{' {
		return nil, c.Shape()
	}
	var out map[string]json.RawMessage
	// c.Decode already validated the enclosing JSON document.
	_ = strictjson.Unmarshal(raw, &out)
	return out, nil
}

func senatorOf(c *client.Client, raw json.RawMessage) (Senator, error) {
	holder, err := objectOf(c, raw)
	if err != nil {
		return Senator{}, err
	}
	ip, err := objectOf(c, holder["IdentificacaoParlamentar"])
	if err != nil {
		return Senator{}, err
	}
	r := reader{obj: ip, ok: true}
	s := Senator{
		Code:     r.reqStr("CodigoParlamentar"),
		Name:     r.reqStr("NomeParlamentar"),
		FullName: r.reqStr("NomeCompletoParlamentar"),
		Gender:   r.reqStr("SexoParlamentar"),
		Party:    r.optStr("SiglaPartidoParlamentar"),
		Uf:       r.reqStr("UfParlamentar"),
		Photo:    r.optStr("UrlFotoParlamentar"),
		Page:     r.optStr("UrlPaginaParlamentar"),
		Email:    r.optStr("EmailParlamentar"),
	}
	if !r.ok {
		return Senator{}, c.Shape()
	}
	return s, nil
}

func matterOf(c *client.Client, raw json.RawMessage) (Matter, error) {
	m, err := objectOf(c, raw)
	if err != nil {
		return Matter{}, err
	}
	r := reader{obj: m, ok: true}
	inProgress, valid := parseInProgress(r.reqStr("tramitando"))
	out := Matter{
		ID:             r.reqInt("id"),
		Code:           r.reqInt("codigoMateria"),
		Identification: r.reqStr("identificacao"),
		InProgress:     inProgress,
		DocumentType:   r.optStr("tipoDocumento"),
		Summary:        r.optStr("ementa"),
		Author:         r.optStr("autoria"),
		PresentedOn:    r.optDate("dataApresentacao"),
		CurrentStatus:  r.optStr("situacaoAtual"),
		Document:       r.optStr("urlDocumento"),
	}
	if !valid || !r.ok {
		return Matter{}, c.Shape()
	}
	return out, nil
}

func parseInProgress(value string) (inProgress, ok bool) {
	switch value {
	case "Sim":
		return true, true
	case "Não":
		return false, true
	default:
		return false, false
	}
}
