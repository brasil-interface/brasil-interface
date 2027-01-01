// Package tcu reads public rulings and debarred legal entities (CNPJ) from TCU (tcu.R1 to R9).
package tcu

import (
	"context"
	"encoding/json"
	"fmt"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	fnRulings    = "tcu.listRulings"
	fnDebarred   = "tcu.listDebarredCompanies"
	rulingsBase  = "https://dados-abertos.apps.tcu.gov.br"
	rulingsPath  = "/api/acordao/recupera-acordaos"
	debarredBase = "https://certidoes.apps.tcu.gov.br"
	debarredPath = "/api/publico/responsaveis-inidoneos"
	maxOffset    = 9_007_199_254_740_991
	maxLimit     = 100
	jsonNull     = "null"
)

// Ruling is one public TCU ruling (acórdão, tcu.R3).
type Ruling struct {
	Key           string  `json:"key"`
	Type          string  `json:"type"`
	Year          string  `json:"year"`
	Title         string  `json:"title"`
	Number        string  `json:"number"`
	MinutesNumber *string `json:"minutesNumber"`
	Panel         string  `json:"panel"`
	SessionDate   string  `json:"sessionDate"`
	Rapporteur    string  `json:"rapporteur"`
	Status        string  `json:"status"`
	Summary       *string `json:"summary"`
	File          *string `json:"file"`
	Pdf           *string `json:"pdf"`
	Link          *string `json:"link"`
}

// DebarredCompany is one debarred legal entity (CNPJ) sanctioned by TCU (tcu.R7).
type DebarredCompany struct {
	CaseNumber        string  `json:"caseNumber"`
	Name              string  `json:"name"`
	Cnpj              *string `json:"cnpj"`
	Municipality      *string `json:"municipality"`
	State             *string `json:"state"`
	RulingNumber      string  `json:"rulingNumber"`
	RulingDate        string  `json:"rulingDate"`
	FinalJudgmentDate string  `json:"finalJudgmentDate"`
	SanctionEndDate   string  `json:"sanctionEndDate"`
	Deliberations     string  `json:"deliberations"`
	Tracking          string  `json:"tracking"`
}

type rawRuling struct {
	Key           json.RawMessage `json:"key"`
	Type          json.RawMessage `json:"tipo"`
	Year          json.RawMessage `json:"anoAcordao"`
	Title         json.RawMessage `json:"titulo"`
	Number        json.RawMessage `json:"numeroAcordao"`
	MinutesNumber json.RawMessage `json:"numeroAta"`
	Panel         json.RawMessage `json:"colegiado"`
	SessionDate   json.RawMessage `json:"dataSessao"`
	Rapporteur    json.RawMessage `json:"relator"`
	Status        json.RawMessage `json:"situacao"`
	Summary       json.RawMessage `json:"sumario"`
	FileURL       json.RawMessage `json:"urlArquivo"`
	PDFURL        json.RawMessage `json:"urlArquivoPdf"`
	URL           json.RawMessage `json:"urlAcordao"`
}

type rawDebarred struct {
	CaseNumber        json.RawMessage `json:"numeroProcessoFormatado"`
	Name              json.RawMessage `json:"nome"`
	RecordType        json.RawMessage `json:"tipoRegistro"`
	RecordNumber      json.RawMessage `json:"numeroRegistro"`
	Municipality      json.RawMessage `json:"municipio"`
	State             json.RawMessage `json:"uf"`
	RulingNumber      json.RawMessage `json:"numeroAcordaoFormatado"`
	RulingDate        json.RawMessage `json:"dataAcordao"`
	FinalJudgmentDate json.RawMessage `json:"dataTransitoEmJulgado"`
	SanctionEndDate   json.RawMessage `json:"dataFinalSancao"`
	DeliberationsURL  json.RawMessage `json:"linkDeliberacoesProcesso"`
	TrackingURL       json.RawMessage `json:"linkAcompanhamentoProcesso"`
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

func (r *reader) brDate(raw json.RawMessage) string {
	s := r.text(raw)
	if len(s) != 10 || s[2] != '/' || s[5] != '/' {
		r.ok = false
		return ""
	}
	iso := s[6:10] + "-" + s[3:5] + "-" + s[0:2]
	if _, ok := calendar.ParseISO(iso); !ok {
		r.ok = false
		return ""
	}
	return iso
}

func checkRulingsRange(offset, limit int64) error {
	if offset < 0 || offset > maxOffset {
		return client.Refuse(fnRulings, apis.KindInvalidArgument, "offset", "tcu.R1",
			"offset must be between 0 and 9007199254740991")
	}
	if limit < 1 || limit > maxLimit {
		return client.Refuse(fnRulings, apis.KindInvalidArgument, "limit", "tcu.R2",
			"limit must be between 1 and 100")
	}
	return nil
}

func rulingFrom(row *rawRuling) (Ruling, bool) {
	r := reader{ok: true}
	item := Ruling{
		Key:           r.text(row.Key),
		Type:          r.text(row.Type),
		Year:          r.text(row.Year),
		Title:         r.text(row.Title),
		Number:        r.text(row.Number),
		MinutesNumber: r.optText(row.MinutesNumber),
		Panel:         r.text(row.Panel),
		SessionDate:   r.brDate(row.SessionDate),
		Rapporteur:    r.text(row.Rapporteur),
		Status:        r.text(row.Status),
		Summary:       r.optText(row.Summary),
		File:          r.optText(row.FileURL),
		Pdf:           r.optText(row.PDFURL),
		Link:          r.optText(row.URL),
	}
	return item, r.ok
}

func debarredFrom(row *rawDebarred) (*DebarredCompany, bool) {
	r := reader{ok: true}
	kind := r.text(row.RecordType)
	if !r.ok {
		return nil, false
	}
	if kind != "CNPJ" {
		return nil, true
	}
	item := DebarredCompany{
		CaseNumber:        r.text(row.CaseNumber),
		Name:              r.text(row.Name),
		Cnpj:              r.optText(row.RecordNumber),
		Municipality:      r.optText(row.Municipality),
		State:             r.optText(row.State),
		RulingNumber:      r.text(row.RulingNumber),
		RulingDate:        r.brDate(row.RulingDate),
		FinalJudgmentDate: r.brDate(row.FinalJudgmentDate),
		SanctionEndDate:   r.brDate(row.SanctionEndDate),
		Deliberations:     r.text(row.DeliberationsURL),
		Tracking:          r.text(row.TrackingURL),
	}
	return &item, r.ok
}

// ListRulings lists public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9).
func ListRulings(ctx context.Context, offset, limit int64, opts ...apis.Option) ([]Ruling, error) {
	c, err := client.New(ctx, fnRulings, rulingsBase, opts)
	if err != nil {
		return nil, err
	}
	if err := checkRulingsRange(offset, limit); err != nil {
		return nil, err
	}
	reply, err := c.Get(ctx, fmt.Sprintf("%s?inicio=%d&quantidade=%d", rulingsPath, offset, limit))
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, "tcu.R5", "HTTP 404")
	}
	return decodeRulings(c, reply.Body)
}

func decodeRulings(c *client.Client, body []byte) ([]Ruling, error) {
	var raw []rawRuling
	if err := c.Decode(body, &raw); err != nil || raw == nil {
		return nil, c.Shape()
	}
	out := make([]Ruling, 0, len(raw))
	for i := range raw {
		item, ok := rulingFrom(&raw[i])
		if !ok {
			return nil, c.Shape()
		}
		out = append(out, item)
	}
	return out, nil
}

// ListDebarredCompanies lists debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8).
// Non-CNPJ rows are skipped so private-citizen data is never returned.
func ListDebarredCompanies(ctx context.Context, opts ...apis.Option) ([]DebarredCompany, error) {
	c, err := client.New(ctx, fnDebarred, debarredBase, opts)
	if err != nil {
		return nil, err
	}
	reply, err := c.Post(ctx, debarredPath, "{}")
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, "tcu.R8", "HTTP 404")
	}
	return decodeDebarred(c, reply.Body)
}

func decodeDebarred(c *client.Client, body []byte) ([]DebarredCompany, error) {
	var raw []rawDebarred
	if err := c.Decode(body, &raw); err != nil || raw == nil {
		return nil, c.Shape()
	}
	out := make([]DebarredCompany, 0)
	for i := range raw {
		item, ok := debarredFrom(&raw[i])
		if !ok {
			return nil, c.Shape()
		}
		if item != nil {
			out = append(out, *item)
		}
	}
	return out, nil
}
