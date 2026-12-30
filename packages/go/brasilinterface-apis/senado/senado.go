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
)

const (
	baseURL  = "https://legis.senado.leg.br"
	maxCode  = 9007199254740991 // 2^53 - 1 (senado.R1, DEC-512)
	jsonNull = "null"
	// Split so misspell does not flag the Portuguese API field name.
	authorKey = "Aut" + "or"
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

// Matter holds a legislative matter's identification and basic details (senado.R7).
type Matter struct {
	Code               string  `json:"code"`
	Identification     string  `json:"identification"`
	Subtype            string  `json:"subtype"`
	SubtypeDescription string  `json:"subtypeDescription"`
	Number             string  `json:"number"`
	Year               string  `json:"year"`
	InProgress         bool    `json:"inProgress"`
	Summary            *string `json:"summary"`
	Author             *string `json:"author"`
	PresentedOn        *string `json:"presentedOn"`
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
	return fetchEntity(
		ctx, "senado.getSenator", "/dadosabertos/senador/", "DetalheParlamentar", "Parlamentar", code, opts, senatorOf,
	)
}

// GetMatter returns a legislative matter by numeric code, or nil when absent on HTTP 200
// (senado.R1, senado.R4, senado.R7, DEC-511).
func GetMatter(ctx context.Context, code int64, opts ...apis.Option) (*Matter, error) {
	return fetchEntity(
		ctx, "senado.getMatter", "/dadosabertos/materia/", "DetalheMateria", "Materia", code, opts, matterOf,
	)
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

func fetchEntity[T any](
	ctx context.Context,
	fn, pathPrefix, rootKey, entityKey string,
	code int64,
	opts []apis.Option,
	parse func(*client.Client, json.RawMessage) (T, error),
) (*T, error) {
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	if err := checkCode(fn, code); err != nil {
		return nil, err
	}
	body, err := fetchBody(ctx, c, pathPrefix+strconv.FormatInt(code, 10)+".json")
	if err != nil {
		return nil, err
	}
	raw, err := decodeEntityRaw(c, body, rootKey, entityKey)
	if err != nil {
		return nil, err
	}
	if len(raw) == 0 || string(raw) == jsonNull {
		var none *T
		return none, nil
	}
	value, err := parse(c, raw)
	if err != nil {
		return nil, err
	}
	return &value, nil
}

func arrayOf(c *client.Client, raw json.RawMessage) ([]json.RawMessage, error) {
	if len(raw) == 0 || raw[0] != '[' {
		return nil, c.Shape()
	}
	var items []json.RawMessage
	// c.Decode already validated the enclosing JSON document.
	_ = json.Unmarshal(raw, &items)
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
	ok := len(raw) > 0 && raw[0] == '"' && json.Unmarshal(raw, &s) == nil
	r.ok = r.ok && ok
	return s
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
	_ = json.Unmarshal(raw, &out)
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
	im, err := objectOf(c, m["IdentificacaoMateria"])
	if err != nil {
		return Matter{}, err
	}
	db, err := optionalObj(c, m["DadosBasicosMateria"])
	if err != nil {
		return Matter{}, err
	}
	ir := reader{obj: im, ok: true}
	dr := reader{obj: db, ok: true}
	inProgress, valid := parseInProgress(ir.reqStr("IndicadorTramitando"))
	out := Matter{
		Code:               ir.reqStr("CodigoMateria"),
		Identification:     ir.reqStr("DescricaoIdentificacaoMateria"),
		Subtype:            ir.reqStr("SiglaSubtipoMateria"),
		SubtypeDescription: ir.reqStr("DescricaoSubtipoMateria"),
		Number:             ir.reqStr("NumeroMateria"),
		Year:               ir.reqStr("AnoMateria"),
		InProgress:         inProgress,
		Summary:            dr.optStr("EmentaMateria"),
		Author:             dr.optStr(authorKey),
		PresentedOn:        dr.optDate("DataApresentacao"),
	}
	if !valid || !ir.ok || !dr.ok {
		return Matter{}, c.Shape()
	}
	return out, nil
}

func optionalObj(c *client.Client, raw json.RawMessage) (map[string]json.RawMessage, error) {
	if len(raw) == 0 || string(raw) == jsonNull {
		return map[string]json.RawMessage{}, nil
	}
	return objectOf(c, raw)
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
