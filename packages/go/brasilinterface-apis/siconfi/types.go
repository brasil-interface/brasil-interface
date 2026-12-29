package siconfi

import (
	"encoding/json"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
)

// StatementType selects the standard or simplified RREO/RGF statement (DEC-523).
type StatementType string

const (
	StatementStandard   StatementType = "standard"
	StatementSimplified StatementType = "simplified"
)

// Periodicity selects quadrimestral or semestral RGF reporting (DEC-523).
type Periodicity string

const (
	PeriodicityQuadrimestral Periodicity = "quadrimestral"
	PeriodicitySemestral     Periodicity = "semestral"
)

// GetRreoOption is an option of GetRreo (C-NET-5).
type GetRreoOption interface{ Apply(*apis.Config) }

// GetRgfOption is an option of GetRgf (C-NET-5).
type GetRgfOption interface{ Apply(*apis.Config) }

// GetDcaOption is an option of GetDca (C-NET-5).
type GetDcaOption interface{ Apply(*apis.Config) }

type rreoStatementOpt struct{ v StatementType }
type rreoAnnexOpt struct{ v string }
type rgfPeriodicityOpt struct{ v Periodicity }
type rgfStatementOpt struct{ v StatementType }
type rgfAnnexOpt struct{ v string }
type dcaAnnexOpt struct{ v string }

func (rreoStatementOpt) Apply(*apis.Config)  {}
func (rreoAnnexOpt) Apply(*apis.Config)      {}
func (rgfPeriodicityOpt) Apply(*apis.Config) {}
func (rgfStatementOpt) Apply(*apis.Config)   {}
func (rgfAnnexOpt) Apply(*apis.Config)       {}
func (dcaAnnexOpt) Apply(*apis.Config)       {}

// GetRreoWithStatementType sets the statement type for GetRreo.
func GetRreoWithStatementType(v StatementType) GetRreoOption { return rreoStatementOpt{v: v} }

// GetRreoWithAnnex filters GetRreo by annex name.
func GetRreoWithAnnex(v string) GetRreoOption { return rreoAnnexOpt{v: v} }

// GetRgfWithPeriodicity sets the periodicity for GetRgf.
func GetRgfWithPeriodicity(v Periodicity) GetRgfOption { return rgfPeriodicityOpt{v: v} }

// GetRgfWithStatementType sets the statement type for GetRgf.
func GetRgfWithStatementType(v StatementType) GetRgfOption { return rgfStatementOpt{v: v} }

// GetRgfWithAnnex filters GetRgf by annex name.
func GetRgfWithAnnex(v string) GetRgfOption { return rgfAnnexOpt{v: v} }

// GetDcaWithAnnex filters GetDca by annex name.
func GetDcaWithAnnex(v string) GetDcaOption { return dcaAnnexOpt{v: v} }

// Entity is one federative entity from `/entes` (siconfi.R3).
type Entity struct {
	IbgeCode   int64   `json:"ibgeCode"`
	Name       string  `json:"name"`
	IsCapital  bool    `json:"isCapital"`
	Region     string  `json:"region"`
	UF         *string `json:"uf"`
	Sphere     string  `json:"sphere"`
	Year       int64   `json:"year"`
	Population int64   `json:"population"`
	CNPJ       string  `json:"cnpj"`
}

// RreoEntry is one row from `/rreo` (siconfi.R4).
type RreoEntry struct {
	Year          int64  `json:"year"`
	StatementType string `json:"statementType"`
	Period        int64  `json:"period"`
	Periodicity   string `json:"periodicity"`
	Institution   string `json:"institution"`
	IbgeCode      int64  `json:"ibgeCode"`
	UF            string `json:"uf"`
	Population    int64  `json:"population"`
	Annex         string `json:"annex"`
	Sphere        string `json:"sphere"`
	Label         string `json:"label"`
	Column        string `json:"column"`
	AccountCode   string `json:"accountCode"`
	Account       string `json:"account"`
	Value         string `json:"value"`
}

// RgfEntry is one row from `/rgf` (siconfi.R5).
type RgfEntry struct {
	Year        int64  `json:"year"`
	Period      int64  `json:"period"`
	Periodicity string `json:"periodicity"`
	Institution string `json:"institution"`
	IbgeCode    int64  `json:"ibgeCode"`
	UF          string `json:"uf"`
	Power       string `json:"power"`
	Population  int64  `json:"population"`
	Annex       string `json:"annex"`
	Sphere      string `json:"sphere"`
	Label       string `json:"label"`
	Column      string `json:"column"`
	AccountCode string `json:"accountCode"`
	Account     string `json:"account"`
	Value       string `json:"value"`
}

// DcaEntry is one row from `/dca` (siconfi.R6).
type DcaEntry struct {
	Year        int64  `json:"year"`
	Institution string `json:"institution"`
	IbgeCode    int64  `json:"ibgeCode"`
	UF          string `json:"uf"`
	Annex       string `json:"annex"`
	Label       string `json:"label"`
	Column      string `json:"column"`
	AccountCode string `json:"accountCode"`
	Account     string `json:"account"`
	Value       string `json:"value"`
	Population  int64  `json:"population"`
}

type rawEntity struct {
	IbgeCode   json.RawMessage `json:"cod_ibge"`
	Name       json.RawMessage `json:"ente"`
	Capital    json.RawMessage `json:"capital"`
	Region     json.RawMessage `json:"regiao"`
	UF         json.RawMessage `json:"uf"`
	Sphere     json.RawMessage `json:"esfera"`
	Year       json.RawMessage `json:"exercicio"`
	Population json.RawMessage `json:"populacao"`
	CNPJ       json.RawMessage `json:"cnpj"`
}

type rawRreo struct {
	Year          json.RawMessage `json:"exercicio"`
	StatementType json.RawMessage `json:"demonstrativo"`
	Period        json.RawMessage `json:"periodo"`
	Periodicity   json.RawMessage `json:"periodicidade"`
	Institution   json.RawMessage `json:"instituicao"`
	IbgeCode      json.RawMessage `json:"cod_ibge"`
	UF            json.RawMessage `json:"uf"`
	Population    json.RawMessage `json:"populacao"`
	Annex         json.RawMessage `json:"anexo"`
	Sphere        json.RawMessage `json:"esfera"`
	Label         json.RawMessage `json:"rotulo"`
	Column        json.RawMessage `json:"coluna"`
	AccountCode   json.RawMessage `json:"cod_conta"`
	Account       json.RawMessage `json:"conta"`
	Value         json.RawMessage `json:"valor"`
}

type rawRgf struct {
	Year        json.RawMessage `json:"exercicio"`
	Period      json.RawMessage `json:"periodo"`
	Periodicity json.RawMessage `json:"periodicidade"`
	Institution json.RawMessage `json:"instituicao"`
	IbgeCode    json.RawMessage `json:"cod_ibge"`
	UF          json.RawMessage `json:"uf"`
	Power       json.RawMessage `json:"co_poder"`
	Population  json.RawMessage `json:"populacao"`
	Annex       json.RawMessage `json:"anexo"`
	Sphere      json.RawMessage `json:"esfera"`
	Label       json.RawMessage `json:"rotulo"`
	Column      json.RawMessage `json:"coluna"`
	AccountCode json.RawMessage `json:"cod_conta"`
	Account     json.RawMessage `json:"conta"`
	Value       json.RawMessage `json:"valor"`
}

type rawDca struct {
	Year        json.RawMessage `json:"exercicio"`
	Institution json.RawMessage `json:"instituicao"`
	IbgeCode    json.RawMessage `json:"cod_ibge"`
	UF          json.RawMessage `json:"uf"`
	Annex       json.RawMessage `json:"anexo"`
	Label       json.RawMessage `json:"rotulo"`
	Column      json.RawMessage `json:"coluna"`
	AccountCode json.RawMessage `json:"cod_conta"`
	Account     json.RawMessage `json:"conta"`
	Value       json.RawMessage `json:"valor"`
	Population  json.RawMessage `json:"populacao"`
}

type reader struct{ ok bool }

func (r *reader) text(raw json.RawMessage) string {
	var s string
	ok := len(raw) > 0 && raw[0] == '"' && json.Unmarshal(raw, &s) == nil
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

func (r *reader) count(raw json.RawMessage) int64 {
	n, ok := jsonnum.Count(raw)
	r.ok = r.ok && ok
	return n
}

func (r *reader) decimal(raw json.RawMessage) string {
	s, ok := jsonnum.Short(raw)
	r.ok = r.ok && ok
	return s
}
