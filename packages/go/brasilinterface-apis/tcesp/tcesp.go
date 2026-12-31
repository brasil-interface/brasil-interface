// Package tcesp reads municipalities and monthly revenues from the TCE-SP Transparência API (tceSp.R1 to R8).
//
// Monetary amounts (Amount) stay verbatim in Brazilian format (e.g. "3.792,38"), without numeric conversion.
package tcesp

import (
	"context"
	"regexp"
	"slices"
	"strconv"
	"strings"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
)

const (
	baseURL  = "https://transparencia.tce.sp.gov.br"
	ruleArgs = "tceSp.R2"
	yearMin  = 2014
	yearMax  = 2100
	monthMin = 1
	monthMax = 12
)

var slugPattern = regexp.MustCompile(`^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$`)

// Municipality is a São Paulo municipality audited by TCE-SP.
type Municipality struct {
	Slug string `json:"slug"`
	Name string `json:"name"`
}

// RevenueQuery is the single input record for ListRevenues (tceSp.R2, DEC-682).
type RevenueQuery struct {
	Municipality string
	Year         int64
	Month        int64
}

// Revenue is one monthly municipal revenue row from TCE-SP.
//
// Amount stays verbatim in Brazilian format (e.g. "3.792,38", "-2.214.853,95"), without numeric conversion (DEC-681).
type Revenue struct {
	Agency      string `json:"agency"`
	Month       string `json:"month"`
	Source      string `json:"source"`
	Application string `json:"application"`
	Heading     string `json:"heading"`
	Subheading  string `json:"subheading"`
	Amount      string `json:"amount"`
}

type rawMunicipality struct {
	Municipio        *string `json:"municipio"`
	MunicipioExtenso *string `json:"municipio_extenso"`
}

type rawRevenue struct {
	Orgao             *string `json:"orgao"`
	Mes               *string `json:"mes"`
	DsFonteRecurso    *string `json:"ds_fonte_recurso"`
	DsCdAplicacaoFixo *string `json:"ds_cd_aplicacao_fixo"`
	DsAlinea          *string `json:"ds_alinea"`
	DsSubalinea       *string `json:"ds_subalinea"`
	VlArrecadacao     *string `json:"vl_arrecadacao"`
}

func validateQuery(function string, q RevenueQuery) (string, error) {
	if client.OverCap(q.Municipality) {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, "municipality", ruleArgs, "municipality exceeds 256 code points",
		)
	}
	slug := client.Trim(q.Municipality)
	if !slugPattern.MatchString(slug) {
		return "", client.Refuse(
			function, apis.KindInvalidArgument, "municipality", ruleArgs, "invalid municipality slug",
		)
	}
	if q.Year < yearMin || q.Year > yearMax {
		return "", client.Refuse(function, apis.KindInvalidArgument, "year", ruleArgs, "year must be 2014..2100")
	}
	if q.Month < monthMin || q.Month > monthMax {
		return "", client.Refuse(function, apis.KindInvalidArgument, "month", ruleArgs, "month must be 1..12")
	}
	return strings.ToLower(slug), nil
}

// ListMunicipalities lists São Paulo municipalities audited by TCE-SP, sorted ascending by Slug (tceSp.R3).
func ListMunicipalities(ctx context.Context, opts ...apis.Option) ([]Municipality, error) {
	const fn = "tceSp.listMunicipalities"
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	body, err := c.Body(ctx, "/api/json/municipios")
	if err != nil {
		return nil, err
	}
	rows, err := client.List(c, body, func(r rawMunicipality) (Municipality, bool) {
		if r.Municipio == nil || r.MunicipioExtenso == nil {
			return Municipality{}, false
		}
		return Municipality{Slug: *r.Municipio, Name: *r.MunicipioExtenso}, true
	})
	if err != nil {
		return nil, err
	}
	slices.SortFunc(rows, func(a, b Municipality) int {
		return strings.Compare(a.Slug, b.Slug)
	})
	return rows, nil
}

// ListRevenues lists monthly revenues for a TCE-SP municipality in server order (tceSp.R4).
//
// Amount stays verbatim in Brazilian format (e.g. "3.792,38"), without numeric conversion (DEC-681).
func ListRevenues(ctx context.Context, query RevenueQuery, opts ...apis.Option) ([]Revenue, error) {
	const fn = "tceSp.listRevenues"
	c, err := client.New(ctx, fn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	slug, err := validateQuery(fn, query)
	if err != nil {
		return nil, err
	}
	y := strconv.FormatInt(query.Year, 10)
	m := strconv.FormatInt(query.Month, 10)
	body, err := c.Body(ctx, "/api/json/receitas/"+slug+"/"+y+"/"+m)
	if err != nil {
		return nil, err
	}
	return client.List(c, body, convertRevenue)
}

func convertRevenue(r rawRevenue) (Revenue, bool) {
	if r.Orgao == nil || r.Mes == nil || r.DsFonteRecurso == nil || r.DsCdAplicacaoFixo == nil ||
		r.DsAlinea == nil || r.DsSubalinea == nil || r.VlArrecadacao == nil {
		return Revenue{}, false
	}
	return Revenue{
		Agency:      *r.Orgao,
		Month:       *r.Mes,
		Source:      *r.DsFonteRecurso,
		Application: *r.DsCdAplicacaoFixo,
		Heading:     *r.DsAlinea,
		Subheading:  *r.DsSubalinea,
		Amount:      *r.VlArrecadacao,
	}, true
}
