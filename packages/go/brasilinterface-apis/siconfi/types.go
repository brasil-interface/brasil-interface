package siconfi

import (
	"encoding/json"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
)

// StatementType selects the standard or simplified RREO/RGF statement (DEC-523).
type StatementType string

const (
	// StatementStandard selects the standard RREO or RGF statement.
	StatementStandard StatementType = "standard"
	// StatementSimplified selects the simplified RREO or RGF statement.
	StatementSimplified StatementType = "simplified"
)

// Periodicity selects quadrimestral or semestral RGF reporting (DEC-523).
type Periodicity string

const (
	// PeriodicityQuadrimestral reports every four months (Q).
	PeriodicityQuadrimestral Periodicity = "quadrimestral"
	// PeriodicitySemestral reports every six months (S).
	PeriodicitySemestral Periodicity = "semestral"
)

// GetRreoOption is an option of GetRreo (C-NET-5).
type GetRreoOption interface{ Apply(*apis.Config) }

// GetRgfOption is an option of GetRgf (C-NET-5).
type GetRgfOption interface{ Apply(*apis.Config) }

// GetDcaOption is an option of GetDca (C-NET-5).
type GetDcaOption interface{ Apply(*apis.Config) }

type (
	rreoStatementOpt  struct{ v StatementType }
	rreoAnnexOpt      struct{ v string }
	rgfPeriodicityOpt struct{ v Periodicity }
	rgfStatementOpt   struct{ v StatementType }
	rgfAnnexOpt       struct{ v string }
	dcaAnnexOpt       struct{ v string }
)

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

type reader struct {
	fields map[string]json.RawMessage
	ok     bool
}

func (r *reader) raw(key string) json.RawMessage {
	v, exists := r.fields[key]
	r.ok = r.ok && exists
	return v
}

func (r *reader) text(key string) string {
	raw := r.raw(key)
	var s string
	ok := len(raw) > 0 && raw[0] == '"' && json.Unmarshal(raw, &s) == nil
	r.ok = r.ok && ok
	return s
}

func (r *reader) optText(key string) *string {
	raw := r.raw(key)
	if string(raw) == jsonNull {
		return nil
	}
	var s string
	ok := len(raw) > 0 && raw[0] == '"' && json.Unmarshal(raw, &s) == nil
	r.ok = r.ok && ok
	return &s
}

func (r *reader) count(key string) int64 {
	n, ok := jsonnum.Count(r.raw(key))
	r.ok = r.ok && ok
	return n
}

func (r *reader) decimal(key string) string {
	s, ok := jsonnum.Short(r.raw(key))
	r.ok = r.ok && ok
	return s
}
