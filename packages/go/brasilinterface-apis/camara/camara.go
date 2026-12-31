// Package camara reads federal deputies and legislative bills from the Câmara dos Deputados Dados Abertos v2 API
// (camara.R1 to R10).
package camara

import (
	"context"
	"encoding/json"
	"regexp"
	"strconv"
	"strings"
	"unicode/utf8"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/jsonnum"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

const (
	baseURL  = "https://dadosabertos.camara.leg.br"
	maxID    = 9007199254740991
	minYear  = 1900
	maxYear  = 2199
	jsonNull = "null"
)

var billTypeRe = regexp.MustCompile(`^[A-Za-z]{1,10}$`)

// DeputySummary is one federal deputy row from GET /api/v2/deputados (camara.R5).
type DeputySummary struct {
	ID          int64   `json:"id"`
	Name        string  `json:"name"`
	Party       string  `json:"party"`
	Uf          string  `json:"uf"`
	Legislature int64   `json:"legislature"`
	Photo       *string `json:"photo"`
	Email       *string `json:"email"`
}

// Deputy is the public detail record from GET /api/v2/deputados/{deputyId} (camara.R6, DEC-501).
type Deputy struct {
	ID          int64   `json:"id"`
	Name        string  `json:"name"`
	CivilName   string  `json:"civilName"`
	Party       string  `json:"party"`
	Uf          string  `json:"uf"`
	Legislature int64   `json:"legislature"`
	Status      *string `json:"status"`
	Email       *string `json:"email"`
	Photo       *string `json:"photo"`
	Education   *string `json:"education"`
	BirthUf     *string `json:"birthUf"`
	BirthCity   *string `json:"birthCity"`
	Website     *string `json:"website"`
}

// BillSummary is one legislative bill row from GET /api/v2/proposicoes (camara.R7).
type BillSummary struct {
	ID          int64   `json:"id"`
	BillType    string  `json:"billType"`
	TypeCode    int64   `json:"typeCode"`
	Number      int64   `json:"number"`
	Year        int64   `json:"year"`
	Summary     string  `json:"summary"`
	PresentedAt *string `json:"presentedAt"`
}

// BillPage is one page of legislative bills from GET /api/v2/proposicoes (camara.R7).
type BillPage struct {
	Items   []BillSummary `json:"items"`
	HasMore bool          `json:"hasMore"`
}

// Bill is the public detail record from GET /api/v2/proposicoes/{billId} (camara.R7).
type Bill struct {
	ID              int64   `json:"id"`
	BillType        string  `json:"billType"`
	TypeCode        int64   `json:"typeCode"`
	Number          int64   `json:"number"`
	Year            int64   `json:"year"`
	Summary         string  `json:"summary"`
	PresentedAt     *string `json:"presentedAt"`
	TypeDescription *string `json:"typeDescription"`
	DetailedSummary *string `json:"detailedSummary"`
	Keywords        *string `json:"keywords"`
	Status          *string `json:"status"`
	StatusBody      *string `json:"statusBody"`
	FullText        *string `json:"fullText"`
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

func (r *reader) intRange(raw json.RawMessage, lo int64) int64 {
	n, ok := jsonnum.Count(raw)
	r.ok = r.ok && ok && n >= lo
	return n
}

func checkIntArg(function, field string, value, lo, hi int64, rule string) error {
	if value < lo || value > hi {
		return client.Refuse(function, apis.KindInvalidArgument, field, rule, field+" is out of range")
	}
	return nil
}

func billTypeOf(function, value string) (string, error) {
	if client.OverCap(value) {
		return "", client.Refuse(function, apis.KindInvalidArgument, "billType", "camara.R3",
			"billType is over 256 code points")
	}
	if !utf8.ValidString(value) {
		return "", client.Refuse(function, apis.KindInvalidInput, "billType", "camara.R3",
			"billType is not valid text")
	}
	raw := client.Trim(value)
	if !billTypeRe.MatchString(raw) {
		return "", client.Refuse(function, apis.KindInvalidArgument, "billType", "camara.R3",
			"billType must be 1 to 10 ASCII letters")
	}
	return strings.ToUpper(raw), nil
}

type rawDeputySummary struct {
	ID          json.RawMessage `json:"id"`
	Nome        json.RawMessage `json:"nome"`
	Partido     json.RawMessage `json:"siglaPartido"`
	Uf          json.RawMessage `json:"siglaUf"`
	Legislature json.RawMessage `json:"idLegislatura"`
	Photo       json.RawMessage `json:"urlFoto"`
	Email       json.RawMessage `json:"email"`
}

type rawCabinet struct {
	Email json.RawMessage `json:"email"`
}

type rawDeputyStatus struct {
	Nome        json.RawMessage `json:"nome"`
	Partido     json.RawMessage `json:"siglaPartido"`
	Uf          json.RawMessage `json:"siglaUf"`
	Legislature json.RawMessage `json:"idLegislatura"`
	Status      json.RawMessage `json:"situacao"`
	Email       json.RawMessage `json:"email"`
	Photo       json.RawMessage `json:"urlFoto"`
	Cabinet     json.RawMessage `json:"gabinete"`
}

type rawDeputy struct {
	ID        json.RawMessage `json:"id"`
	CivilName json.RawMessage `json:"nomeCivil"`
	Status    json.RawMessage `json:"ultimoStatus"`
	Education json.RawMessage `json:"escolaridade"`
	BirthUf   json.RawMessage `json:"ufNascimento"`
	BirthCity json.RawMessage `json:"municipioNascimento"`
	Website   json.RawMessage `json:"urlWebsite"`
}

type rawBillSummary struct {
	ID          json.RawMessage `json:"id"`
	BillType    json.RawMessage `json:"siglaTipo"`
	TypeCode    json.RawMessage `json:"codTipo"`
	Number      json.RawMessage `json:"numero"`
	Year        json.RawMessage `json:"ano"`
	Summary     json.RawMessage `json:"ementa"`
	PresentedAt json.RawMessage `json:"dataApresentacao"`
}

type rawBillStatus struct {
	Status     json.RawMessage `json:"descricaoSituacao"`
	StatusBody json.RawMessage `json:"siglaOrgao"`
}

type rawBill struct {
	rawBillSummary
	TypeDescription json.RawMessage `json:"descricaoTipo"`
	DetailedSummary json.RawMessage `json:"ementaDetalhada"`
	Keywords        json.RawMessage `json:"keywords"`
	ProcStatus      json.RawMessage `json:"statusProposicao"`
	FullText        json.RawMessage `json:"urlInteiroTeor"`
}

func deputySummaryOf(raw *rawDeputySummary) (DeputySummary, bool) {
	r := reader{ok: true}
	out := DeputySummary{
		ID:          r.intRange(raw.ID, 1),
		Name:        r.text(raw.Nome),
		Party:       r.text(raw.Partido),
		Uf:          r.text(raw.Uf),
		Legislature: r.intRange(raw.Legislature, 0),
		Photo:       r.optText(raw.Photo),
		Email:       r.optText(raw.Email),
	}
	return out, r.ok
}

// cabinetEmail reads the e-mail of the cabinet, which counts only when the deputy has none of their own.
func cabinetEmail(own *string, raw json.RawMessage, r *reader) (*string, bool) {
	if string(raw) == jsonNull || (own != nil && len(raw) > 0 && raw[0] == '{') {
		return own, true
	}
	var cab rawCabinet
	if len(raw) == 0 || raw[0] != '{' || strictjson.Unmarshal(raw, &cab) != nil {
		return nil, false
	}
	return r.optText(cab.Email), true
}

func deputyOf(raw *rawDeputy) (Deputy, bool) {
	r := reader{ok: true}
	var st rawDeputyStatus
	if len(raw.Status) == 0 || raw.Status[0] != '{' || strictjson.Unmarshal(raw.Status, &st) != nil {
		return Deputy{}, false
	}
	email, ok := cabinetEmail(r.optText(st.Email), st.Cabinet, &r)
	if !ok {
		return Deputy{}, false
	}
	out := Deputy{
		ID:          r.intRange(raw.ID, 1),
		Name:        r.text(st.Nome),
		CivilName:   r.text(raw.CivilName),
		Party:       r.text(st.Partido),
		Uf:          r.text(st.Uf),
		Legislature: r.intRange(st.Legislature, 0),
		Status:      r.optText(st.Status),
		Email:       email,
		Photo:       r.optText(st.Photo),
		Education:   r.optText(raw.Education),
		BirthUf:     r.optText(raw.BirthUf),
		BirthCity:   r.optText(raw.BirthCity),
		Website:     r.optText(raw.Website),
	}
	return out, r.ok
}

func billSummaryOf(raw *rawBillSummary) (BillSummary, bool) {
	r := reader{ok: true}
	out := BillSummary{
		ID:          r.intRange(raw.ID, 1),
		BillType:    r.text(raw.BillType),
		TypeCode:    r.intRange(raw.TypeCode, 0),
		Number:      r.intRange(raw.Number, 0),
		Year:        r.intRange(raw.Year, 0),
		Summary:     r.text(raw.Summary),
		PresentedAt: r.optText(raw.PresentedAt),
	}
	return out, r.ok
}

func billOf(raw *rawBill) (Bill, bool) {
	base, ok := billSummaryOf(&raw.rawBillSummary)
	if !ok {
		return Bill{}, false
	}
	r := reader{ok: true}
	var status, statusBody *string
	if string(raw.ProcStatus) != jsonNull {
		var ps rawBillStatus
		if len(raw.ProcStatus) == 0 || raw.ProcStatus[0] != '{' || strictjson.Unmarshal(raw.ProcStatus, &ps) != nil {
			return Bill{}, false
		}
		status = r.optText(ps.Status)
		statusBody = r.optText(ps.StatusBody)
	}
	out := Bill{
		ID:              base.ID,
		BillType:        base.BillType,
		TypeCode:        base.TypeCode,
		Number:          base.Number,
		Year:            base.Year,
		Summary:         base.Summary,
		PresentedAt:     base.PresentedAt,
		TypeDescription: r.optText(raw.TypeDescription),
		DetailedSummary: r.optText(raw.DetailedSummary),
		Keywords:        r.optText(raw.Keywords),
		Status:          status,
		StatusBody:      statusBody,
		FullText:        r.optText(raw.FullText),
	}
	return out, r.ok
}

func fetchList[R, T any](ctx context.Context, c *client.Client, path string, conv func(*R) (T, bool)) ([]T, error) {
	reply, err := c.Get(ctx, path)
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		return nil, c.Error(apis.KindNotFound, "camara.R8", "HTTP 404")
	}
	var env struct {
		Dados []R `json:"dados"`
	}
	if err := c.Decode(reply.Body, &env); err != nil {
		return nil, err
	}
	if env.Dados == nil {
		return nil, c.Shape()
	}
	out := make([]T, 0, len(env.Dados))
	for i := range env.Dados {
		item, ok := conv(&env.Dados[i])
		if !ok {
			return nil, c.Shape()
		}
		out = append(out, item)
	}
	return out, nil
}

func decodeOne[R, T any](c *client.Client, body []byte, conv func(*R) (T, bool)) (*T, error) {
	var env struct {
		Dados json.RawMessage `json:"dados"`
	}
	if err := c.Decode(body, &env); err != nil {
		return nil, err
	}
	var raw R
	if len(env.Dados) == 0 || env.Dados[0] != '{' || strictjson.Unmarshal(env.Dados, &raw) != nil {
		return nil, c.Shape()
	}
	out, ok := conv(&raw)
	if !ok {
		return nil, c.Shape()
	}
	return &out, nil
}

func fetchOne[R, T any](
	ctx context.Context,
	function, field string,
	id int64,
	route string,
	opts []apis.Option,
	conv func(*R) (T, bool),
) (*T, error) {
	c, err := client.New(ctx, function, baseURL, opts)
	if err != nil {
		return nil, err
	}
	if err := checkIntArg(function, field, id, 1, maxID, "camara.R2"); err != nil {
		return nil, err
	}
	reply, err := c.Get(ctx, route+strconv.FormatInt(id, 10))
	if err != nil {
		return nil, err
	}
	if reply.NotFound {
		var none *T
		return none, nil
	}
	return decodeOne(c, reply.Body, conv)
}

// ListDeputies lists federal deputies of one UF (up to 100 per call).
func ListDeputies(ctx context.Context, uf string, opts ...apis.Option) ([]DeputySummary, error) {
	const function = "camara.listDeputies"
	c, err := client.New(ctx, function, baseURL, opts)
	if err != nil {
		return nil, err
	}
	code, ok := client.UfOf(client.Trim(uf))
	if !ok {
		return nil, client.Refuse(function, apis.KindInvalidArgument, "uf", "C-NORM-9", "uf is not one of the 27 codes")
	}
	path := "/api/v2/deputados?siglaUf=" + code + "&itens=100&ordem=ASC&ordenarPor=nome"
	return fetchList(ctx, c, path, deputySummaryOf)
}

// GetDeputy returns public details of one deputy by id, or nil on HTTP 404.
func GetDeputy(ctx context.Context, deputyID int64, opts ...apis.Option) (*Deputy, error) {
	return fetchOne(ctx, "camara.getDeputy", "deputyId", deputyID, "/api/v2/deputados/", opts, deputyOf)
}

type rawLink struct {
	Rel json.RawMessage `json:"rel"`
}

func hasNextLink(raw json.RawMessage) (hasNext, ok bool) {
	if len(raw) == 0 || raw[0] != '[' {
		return false, false
	}
	var links []rawLink
	if strictjson.Unmarshal(raw, &links) != nil {
		return false, false
	}
	r := reader{ok: true}
	for i := range links {
		if r.text(links[i].Rel) == "next" {
			hasNext = true
		}
	}
	return hasNext, r.ok
}

func decodeBillPage(c *client.Client, body []byte) (BillPage, error) {
	var env struct {
		Dados []rawBillSummary `json:"dados"`
		Links json.RawMessage  `json:"links"`
	}
	if err := c.Decode(body, &env); err != nil {
		return BillPage{}, err
	}
	if env.Dados == nil {
		return BillPage{}, c.Shape()
	}
	items := make([]BillSummary, 0, len(env.Dados))
	for i := range env.Dados {
		item, ok := billSummaryOf(&env.Dados[i])
		if !ok {
			return BillPage{}, c.Shape()
		}
		items = append(items, item)
	}
	hasMore, ok := hasNextLink(env.Links)
	if !ok {
		return BillPage{}, c.Shape()
	}
	return BillPage{Items: items, HasMore: hasMore}, nil
}

// ListBills lists one page of legislative bills by type code, year and page (up to 100 per call).
func ListBills(ctx context.Context, billType string, year, page int64, opts ...apis.Option) (BillPage, error) {
	const function = "camara.listBills"
	c, err := client.New(ctx, function, baseURL, opts)
	if err != nil {
		return BillPage{}, err
	}
	kind, err := billTypeOf(function, billType)
	if err != nil {
		return BillPage{}, err
	}
	if err := checkIntArg(function, "year", year, minYear, maxYear, "camara.R3"); err != nil {
		return BillPage{}, err
	}
	if err := checkIntArg(function, "page", page, 1, maxID, "camara.R3"); err != nil {
		return BillPage{}, err
	}
	yearStr := strconv.FormatInt(year, 10)
	pageStr := strconv.FormatInt(page, 10)
	path := "/api/v2/proposicoes?siglaTipo=" + kind + "&ano=" + yearStr +
		"&pagina=" + pageStr + "&itens=100&ordem=ASC&ordenarPor=id"
	reply, err := c.Get(ctx, path)
	if err != nil {
		return BillPage{}, err
	}
	if reply.NotFound {
		return BillPage{}, c.Error(apis.KindNotFound, "camara.R8", "HTTP 404")
	}
	return decodeBillPage(c, reply.Body)
}

// GetBill returns public details of one legislative bill by id, or nil on HTTP 404.
func GetBill(ctx context.Context, billID int64, opts ...apis.Option) (*Bill, error) {
	return fetchOne(ctx, "camara.getBill", "billId", billID, "/api/v2/proposicoes/", opts, billOf)
}
