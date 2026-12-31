// Package pncp reads public procurement notices and government organs from the PNCP public API (pncp.R1 to R9).
//
// Endpoint discovery referenced github.com/Mcp-Brasil/mcp-brasil (MIT); no code was copied.
package pncp

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
)

const (
	listFn      = "pncp.listTenders"
	organFn     = "pncp.getOrgan"
	baseURL     = "https://pncp.gov.br"
	pageSize    = 10
	modalityMax = 9999
	wholeMax    = (1 << 53) - 1
	cnpjLen     = 14
)

var (
	cnpjDigits = regexp.MustCompile(`^[0-9A-Za-z]{12}\d{2}$`)
	wholeText  = regexp.MustCompile(`^\d+$`)
	isoDate    = regexp.MustCompile(`^\d{4}-\d{2}-\d{2}$`)
)

// TenderQuery holds query parameters for ListTenders (pncp.R2).
type TenderQuery struct {
	StartDate string `json:"startDate"`
	EndDate   string `json:"endDate"`
	Modality  int64  `json:"modality"`
	Page      *int64 `json:"page"`
}

// Tender is a public procurement notice summary returned by ListTenders (pncp.R4).
type Tender struct {
	ControlNumber  string  `json:"controlNumber"`
	PurchaseNumber string  `json:"purchaseNumber"`
	Year           int64   `json:"year"`
	Process        *string `json:"process"`
	OrganCnpj      string  `json:"organCnpj"`
	OrganName      string  `json:"organName"`
	UnitName       string  `json:"unitName"`
	Municipality   string  `json:"municipality"`
	Uf             string  `json:"uf"`
	ModalityID     int64   `json:"modalityId"`
	ModalityName   string  `json:"modalityName"`
	Status         string  `json:"status"`
	Description    string  `json:"description"`
	EstimatedTotal *string `json:"estimatedTotal"`
	PublishedAt    string  `json:"publishedAt"`
}

// TenderPage is one page of Tender notices (pncp.R4).
type TenderPage struct {
	Items   []Tender `json:"items"`
	HasMore bool     `json:"hasMore"`
}

// Organ is public government organ metadata returned by GetOrgan (pncp.R6).
type Organ struct {
	Cnpj            string  `json:"cnpj"`
	LegalName       string  `json:"legalName"`
	TradeName       *string `json:"tradeName"`
	LegalNatureCode *string `json:"legalNatureCode"`
	LegalNature     *string `json:"legalNature"`
	Sphere          *string `json:"sphere"`
	Power           *string `json:"power"`
	Status          *string `json:"status"`
	Active          bool    `json:"active"`
	Validated       bool    `json:"validated"`
}

type tenderPageWire struct {
	Data       []tenderWire    `json:"data"`
	Remaining  json.RawMessage `json:"paginasRestantes"`
	PageNumber json.RawMessage `json:"numeroPagina"`
	TotalPages json.RawMessage `json:"totalPaginas"`
}

type organEntityWire struct {
	Cnpj      *string `json:"cnpj"`
	LegalName *string `json:"razaoSocial"`
}

type unitWire struct {
	UnitName     *string `json:"nomeUnidade"`
	Municipality *string `json:"municipioNome"`
	Uf           *string `json:"ufSigla"`
}

type tenderWire struct {
	ControlNumber  *string          `json:"numeroControlePNCP"`
	PurchaseNumber *string          `json:"numeroCompra"`
	Year           json.RawMessage  `json:"anoCompra"`
	Process        *string          `json:"processo"`
	Organ          *organEntityWire `json:"orgaoEntidade"`
	Unit           *unitWire        `json:"unidadeOrgao"`
	ModalityID     json.RawMessage  `json:"modalidadeId"`
	ModalityName   *string          `json:"modalidadeNome"`
	Status         *string          `json:"situacaoCompraNome"`
	Object         *string          `json:"objetoCompra"`
	EstimatedTotal json.RawMessage  `json:"valorTotalEstimado"`
	PublishedAt    *string          `json:"dataPublicacaoPncp"`
}

type organWire struct {
	Cnpj            *string `json:"cnpj"`
	LegalName       *string `json:"razaoSocial"`
	TradeName       *string `json:"nomeFantasia"`
	LegalNatureCode *string `json:"codigoNaturezaJuridica"`
	LegalNature     *string `json:"descricaoNaturezaJuridica"`
	Sphere          *string `json:"esferaId"`
	Power           *string `json:"poderId"`
	Status          *string `json:"situacaoCadastral"`
	Active          *bool   `json:"statusAtivo"`
	Validated       *bool   `json:"validado"`
}

func badQuery(kind apis.Kind, field, msg string) error {
	return client.Refuse(listFn, kind, field, "pncp.R2", msg)
}

func parseQueryDate(field, value string) (int64, error) {
	if !isoDate.MatchString(value) {
		return 0, badQuery(apis.KindInvalidInput, field, field+" is not an ISO date")
	}
	day, ok := calendar.ParseISO(value)
	if !ok {
		return 0, badQuery(apis.KindInvalidInput, field, field+" is not an ISO date")
	}
	return day, nil
}

func compactDate(day int64) string {
	y, m, d := calendar.Civil(day)
	return fmt.Sprintf("%04d%02d%02d", y, m, d)
}

func checkRange(field string, value, maxVal int64, msg string) error {
	if value < 1 || value > maxVal {
		return badQuery(apis.KindInvalidArgument, field, msg)
	}
	return nil
}

type parsedQuery struct {
	start    string
	end      string
	modality int64
	page     int64
}

func parseQuery(q TenderQuery) (parsedQuery, error) {
	sDay, err := parseQueryDate("startDate", q.StartDate)
	if err != nil {
		return parsedQuery{}, err
	}
	eDay, err := parseQueryDate("endDate", q.EndDate)
	if err != nil {
		return parsedQuery{}, err
	}
	if err := checkRange("modality", q.Modality, modalityMax, "modality must be in [1, 9999]"); err != nil {
		return parsedQuery{}, err
	}
	page := int64(1)
	if q.Page != nil {
		page = *q.Page
	}
	if err := checkRange("page", page, wholeMax, "page must be in [1, 2^53 - 1]"); err != nil {
		return parsedQuery{}, err
	}
	if sDay > eDay {
		return parsedQuery{}, badQuery(apis.KindInvalidArgument, "endDate", "endDate must be on or after startDate")
	}
	return parsedQuery{
		start: compactDate(sDay), end: compactDate(eDay), modality: q.Modality, page: page,
	}, nil
}

func cnpjOf(value string) (string, error) {
	if client.OverCap(value) {
		return "", client.Refuse(organFn, apis.KindInvalidArgument, "cnpj", "pncp.R5", "cnpj is over 256 code points")
	}
	if !utf8.ValidString(value) {
		return "", client.Refuse(organFn, apis.KindInvalidInput, "cnpj", "pncp.R5", "cnpj is not valid text")
	}
	digits := strings.Map(func(r rune) rune {
		if r == '.' || r == '/' || r == '-' || r == ' ' {
			return -1
		}
		return r
	}, client.Trim(value))
	if len(digits) != cnpjLen || !cnpjDigits.MatchString(digits) {
		msg := "cnpj must be 12 alphanumeric characters and 2 digits"
		return "", client.Refuse(organFn, apis.KindInvalidArgument, "cnpj", "pncp.R5", msg)
	}
	return strings.ToUpper(digits), nil
}

func wholeOf(c *client.Client, raw json.RawMessage) (int64, error) {
	text := strings.TrimSpace(string(raw))
	if !wholeText.MatchString(text) {
		return 0, c.Shape()
	}
	val, err := strconv.ParseInt(text, 10, 64)
	if err != nil || val > wholeMax {
		return 0, c.Shape()
	}
	return val, nil
}

func optDecimal(c *client.Client, raw json.RawMessage) (*string, error) {
	trimmed := strings.TrimSpace(string(raw))
	if trimmed == "" || trimmed == "null" {
		var none *string
		return none, nil
	}
	text, ok := jsonnum.Short(raw)
	if !ok {
		return nil, c.Shape()
	}
	return &text, nil
}

func comparePages(c *client.Client, wire *tenderPageWire) (bool, error) {
	pg, err := wholeOf(c, wire.PageNumber)
	if err != nil {
		return false, err
	}
	total, err := wholeOf(c, wire.TotalPages)
	if err != nil {
		return false, err
	}
	return pg < total, nil
}

func hasMoreOf(c *client.Client, wire *tenderPageWire) (bool, error) {
	rem := strings.TrimSpace(string(wire.Remaining))
	if rem != "" && rem != "null" {
		val, err := wholeOf(c, wire.Remaining)
		return err == nil && val > 0, err
	}
	if len(wire.PageNumber) > 0 && len(wire.TotalPages) > 0 {
		return comparePages(c, wire)
	}
	return false, c.Shape()
}

func allPresent(ptrs ...*string) bool {
	for _, p := range ptrs {
		if p == nil {
			return false
		}
	}
	return true
}

func hasTenderFields(row *tenderWire) bool {
	if row.Organ == nil || row.Unit == nil {
		return false
	}
	return allPresent(
		row.ControlNumber, row.PurchaseNumber, row.Organ.Cnpj, row.Organ.LegalName,
		row.Unit.UnitName, row.Unit.Municipality, row.Unit.Uf,
		row.ModalityName, row.Status, row.Object, row.PublishedAt,
	)
}

func tenderOf(c *client.Client, row *tenderWire) (Tender, error) {
	if !hasTenderFields(row) {
		return Tender{}, c.Shape()
	}
	year, err := wholeOf(c, row.Year)
	if err != nil {
		return Tender{}, err
	}
	modID, err := wholeOf(c, row.ModalityID)
	if err != nil {
		return Tender{}, err
	}
	est, err := optDecimal(c, row.EstimatedTotal)
	if err != nil {
		return Tender{}, err
	}
	return Tender{
		ControlNumber: *row.ControlNumber, PurchaseNumber: *row.PurchaseNumber,
		Year: year, Process: row.Process,
		OrganCnpj: *row.Organ.Cnpj, OrganName: *row.Organ.LegalName,
		UnitName: *row.Unit.UnitName, Municipality: *row.Unit.Municipality, Uf: *row.Unit.Uf,
		ModalityID: modID, ModalityName: *row.ModalityName, Status: *row.Status,
		Description: *row.Object, EstimatedTotal: est, PublishedAt: *row.PublishedAt,
	}, nil
}

func decodePage(c *client.Client, body []byte) (TenderPage, error) {
	var wire tenderPageWire
	if err := c.Decode(body, &wire); err != nil {
		return TenderPage{}, err
	}
	if wire.Data == nil {
		return TenderPage{}, c.Shape()
	}
	hasMore, err := hasMoreOf(c, &wire)
	if err != nil {
		return TenderPage{}, err
	}
	items := make([]Tender, 0, len(wire.Data))
	for i := range wire.Data {
		item, err := tenderOf(c, &wire.Data[i])
		if err != nil {
			return TenderPage{}, err
		}
		items = append(items, item)
	}
	return TenderPage{Items: items, HasMore: hasMore}, nil
}

// ListTenders lists one page of public procurement notices published on PNCP (pncp.R1 to R4).
func ListTenders(ctx context.Context, query TenderQuery, opts ...apis.Option) (TenderPage, error) {
	c, err := client.New(ctx, listFn, baseURL, opts)
	if err != nil {
		return TenderPage{}, err
	}
	pq, err := parseQuery(query)
	if err != nil {
		return TenderPage{}, err
	}
	path := fmt.Sprintf(
		"/api/consulta/v1/contratacoes/publicacao"+
			"?dataInicial=%s&dataFinal=%s&codigoModalidadeContratacao=%d&pagina=%d&tamanhoPagina=%d",
		pq.start, pq.end, pq.modality, pq.page, pageSize,
	)
	reply, err := c.Get(ctx, path)
	if err != nil {
		return TenderPage{}, err
	}
	if reply.NotFound {
		return TenderPage{}, c.Error(apis.KindNotFound, "pncp.R7", "HTTP 404")
	}
	if reply.Status == http.StatusNoContent {
		return TenderPage{Items: []Tender{}, HasMore: false}, nil
	}
	return decodePage(c, reply.Body)
}

// GetOrgan looks up public metadata for a government organ by CNPJ on PNCP, or nil when not found (pncp.R5, R6).
func GetOrgan(ctx context.Context, cnpj string, opts ...apis.Option) (*Organ, error) {
	c, err := client.New(ctx, organFn, baseURL, opts)
	if err != nil {
		return nil, err
	}
	digits, err := cnpjOf(cnpj)
	if err != nil {
		return nil, err
	}
	reply, err := c.Refusing("cnpj", "pncp.R5").Get(ctx, "/api/pncp/v1/orgaos/"+digits)
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		var none *Organ
		return none, nil
	}
	var wire organWire
	if err := c.Decode(reply.Body, &wire); err != nil {
		return nil, err
	}
	if wire.Cnpj == nil || wire.LegalName == nil || wire.Active == nil || wire.Validated == nil {
		return nil, c.Shape()
	}
	return &Organ{
		Cnpj:            *wire.Cnpj,
		LegalName:       *wire.LegalName,
		TradeName:       wire.TradeName,
		LegalNatureCode: wire.LegalNatureCode,
		LegalNature:     wire.LegalNature,
		Sphere:          wire.Sphere,
		Power:           wire.Power,
		Status:          wire.Status,
		Active:          *wire.Active,
		Validated:       *wire.Validated,
	}, nil
}
