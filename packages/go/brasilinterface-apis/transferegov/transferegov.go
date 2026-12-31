// Package transferegov reads special transfer action plans (Emendas PIX) from the TransfereGov PostgREST API,
// excluding all bank, branch and account fields (DEC-665, DEC-666, DEC-667, DEC-668).
package transferegov

import (
	"context"
	"encoding/json"
	"strconv"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	function = "transferegov.listActionPlans"
	baseURL  = "https://api.transferegov.gestao.gov.br"
	route    = "/transferenciasespeciais/plano_acao_especial"
	pageSize = 100
	yearMin  = 2020
	yearMax  = 9999
	pageMax  = 1_000_000
	jsonNull = "null"
	columns  = "id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao," +
		"situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao," +
		"uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao," +
		"ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao," +
		"sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao," +
		"codigo_emenda_parlamentar_formatado_plano_acao," +
		"codigo_descricao_areas_poli" + "ticas_publicas_plano_acao," +
		"descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao," +
		"valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa"
)

// ActionPlanQuery holds the filters and page number for ListActionPlans (DEC-666).
type ActionPlanQuery struct {
	Year            *int64  `json:"year"`
	BeneficiaryCnpj *string `json:"beneficiaryCnpj"`
	Page            *int64  `json:"page"`
}

// ActionPlan is one special transfer action plan without bank, branch or account fields (DEC-665).
type ActionPlan struct {
	ID                     int64   `json:"id"`
	Code                   string  `json:"code"`
	Year                   int64   `json:"year"`
	Modality               string  `json:"modality"`
	Status                 string  `json:"status"`
	BeneficiaryCnpj        string  `json:"beneficiaryCnpj"`
	BeneficiaryName        string  `json:"beneficiaryName"`
	BeneficiaryUf          string  `json:"beneficiaryUf"`
	ParliamentarianName    string  `json:"parliamentarianName"`
	AmendmentYear          string  `json:"amendmentYear"`
	ParliamentarianCode    string  `json:"parliamentarianCode"`
	AmendmentSequence      int64   `json:"amendmentSequence"`
	AmendmentNumber        string  `json:"amendmentNumber"`
	AmendmentFormattedCode string  `json:"amendmentFormattedCode"`
	PolicyAreas            *string `json:"policyAreas"`
	BudgetDescription      *string `json:"budgetDescription"`
	ImpedimentReason       *string `json:"impedimentReason"`
	CurrentExpenseAmount   string  `json:"currentExpenseAmount"`
	InvestmentAmount       string  `json:"investmentAmount"`
	ProgramID              int64   `json:"programId"`
}

// ActionPlanPage is one page of action plans with lookahead HasMore (DEC-667).
type ActionPlanPage struct {
	Items   []ActionPlan `json:"items"`
	HasMore bool         `json:"hasMore"`
}

// ListActionPlans returns one page of special transfer action plans without bank data (transferegov.R1 to R8).
func ListActionPlans(ctx context.Context, query ActionPlanQuery, opts ...apis.Option) (ActionPlanPage, error) {
	c, err := client.New(ctx, function, baseURL, opts)
	if err != nil {
		return ActionPlanPage{}, err
	}
	q, err := checkQuery(query)
	if err != nil {
		return ActionPlanPage{}, err
	}
	reply, err := c.Get(ctx, buildPath(q.year, q.cnpj, q.page))
	if err != nil {
		return ActionPlanPage{}, err
	}
	if reply.NotFound {
		return ActionPlanPage{}, c.Error(apis.KindNotFound, "transferegov.R6", "HTTP 404")
	}
	return decodePage(c, reply.Body)
}

func buildPath(year *int64, cnpj *string, page int64) string {
	parts := []string{"select=" + columns}
	if year != nil {
		parts = append(parts, "ano_plano_acao=eq."+strconv.FormatInt(*year, 10))
	}
	if cnpj != nil {
		parts = append(parts, "cnpj_beneficiario_plano_acao=eq."+*cnpj)
	}
	parts = append(
		parts,
		"order=id_plano_acao.asc",
		"limit="+strconv.Itoa(pageSize+1),
		"offset="+strconv.FormatInt((page-1)*pageSize, 10),
	)
	return route + "?" + strings.Join(parts, "&")
}

const policyAreasCol = "codigo_descricao_areas_poli" + "ticas_publicas_plano_acao"

type checkedQuery struct {
	year *int64
	cnpj *string
	page int64
}

func checkQuery(q ActionPlanQuery) (checkedQuery, error) {
	if err := checkRange("year", q.Year, yearMin, yearMax); err != nil {
		return checkedQuery{}, err
	}
	var cnpj *string
	if q.BeneficiaryCnpj != nil {
		norm, err := normalizeCnpj(*q.BeneficiaryCnpj)
		if err != nil {
			return checkedQuery{}, err
		}
		cnpj = &norm
	}
	if err := checkRange("page", q.Page, 1, pageMax); err != nil {
		return checkedQuery{}, err
	}
	page := int64(1)
	if q.Page != nil {
		page = *q.Page
	}
	return checkedQuery{year: q.Year, cnpj: cnpj, page: page}, nil
}

func checkRange(field string, value *int64, low, high int64) error {
	if value != nil && (*value < low || *value > high) {
		return client.Refuse(function, apis.KindInvalidArgument, field, "transferegov.R1",
			field+" out of range")
	}
	return nil
}

func normalizeCnpj(value string) (string, error) {
	if !utf8.ValidString(value) {
		return "", client.Refuse(function, apis.KindInvalidArgument, "beneficiaryCnpj", "transferegov.R1",
			"beneficiaryCnpj is not valid text")
	}
	if client.OverCap(value) {
		return "", client.Refuse(function, apis.KindInvalidArgument, "beneficiaryCnpj", "transferegov.R1",
			"beneficiaryCnpj is over 256 code points")
	}
	cleaned := stripSeparators(client.Trim(value))
	if !isCnpjShape(cleaned) {
		return "", client.Refuse(function, apis.KindInvalidArgument, "beneficiaryCnpj", "transferegov.R1",
			"beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits")
	}
	return strings.ToUpper(cleaned), nil
}

func stripSeparators(value string) string {
	out := make([]byte, 0, len(value))
	for i := range len(value) {
		ch := value[i]
		if ch != '.' && ch != '/' && ch != '-' && ch != ' ' {
			out = append(out, ch)
		}
	}
	return string(out)
}

func isASCIIAlnum(ch byte) bool {
	return (ch >= '0' && ch <= '9') || (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z')
}

func isCnpjShape(s string) bool {
	if len(s) != 14 {
		return false
	}
	for i := range 12 {
		if !isASCIIAlnum(s[i]) {
			return false
		}
	}
	return s[12] >= '0' && s[12] <= '9' && s[13] >= '0' && s[13] <= '9'
}

func decodePage(c *client.Client, body []byte) (ActionPlanPage, error) {
	var rows []map[string]json.RawMessage
	if err := c.Decode(body, &rows); err != nil {
		return ActionPlanPage{}, err
	}
	if rows == nil {
		return ActionPlanPage{}, c.Shape()
	}
	items := make([]ActionPlan, 0, len(rows))
	for _, row := range rows {
		item, ok := decodeRow(row)
		if !ok {
			return ActionPlanPage{}, c.Shape()
		}
		items = append(items, item)
	}
	hasMore := len(items) > pageSize
	if hasMore {
		items = items[:pageSize]
	}
	return ActionPlanPage{Items: items, HasMore: hasMore}, nil
}

func decodeRow(raw map[string]json.RawMessage) (ActionPlan, bool) {
	r := reader{ok: true}
	p := ActionPlan{
		ID:                     r.count(raw["id_plano_acao"]),
		Code:                   r.text(raw["codigo_plano_acao"]),
		Year:                   r.count(raw["ano_plano_acao"]),
		Modality:               r.text(raw["modalidade_plano_acao"]),
		Status:                 r.text(raw["situacao_plano_acao"]),
		BeneficiaryCnpj:        r.text(raw["cnpj_beneficiario_plano_acao"]),
		BeneficiaryName:        r.text(raw["nome_beneficiario_plano_acao"]),
		BeneficiaryUf:          r.text(raw["uf_beneficiario_plano_acao"]),
		ParliamentarianName:    r.text(raw["nome_parlamentar_emenda_plano_acao"]),
		AmendmentYear:          r.text(raw["ano_emenda_parlamentar_plano_acao"]),
		ParliamentarianCode:    r.text(raw["codigo_parlamentar_emenda_plano_acao"]),
		AmendmentSequence:      r.count(raw["sequencial_emenda_parlamentar_plano_acao"]),
		AmendmentNumber:        r.text(raw["numero_emenda_parlamentar_plano_acao"]),
		AmendmentFormattedCode: r.text(raw["codigo_emenda_parlamentar_formatado_plano_acao"]),
		PolicyAreas:            r.optText(raw[policyAreasCol]),
		BudgetDescription:      r.optText(raw["descricao_programacao_orcamentaria_plano_acao"]),
		ImpedimentReason:       r.optText(raw["motivo_impedimento_plano_acao"]),
		CurrentExpenseAmount:   r.decimal(raw["valor_custeio_plano_acao"]),
		InvestmentAmount:       r.decimal(raw["valor_investimento_plano_acao"]),
		ProgramID:              r.count(raw["id_programa"]),
	}
	return p, r.ok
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
