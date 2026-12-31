// Package receivedinvoice reads the invoices (NF-e) and events that the tax authority keeps for a company, from
// NFeDistribuicaoDFe, which needs the company's own ICP-Brasil certificate (receivedInvoice.R1 to R10).
package receivedinvoice

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"fmt"
	"net/http"
	"regexp"
	"strings"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/docnumber"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/xmltree"
)

const (
	productionURL = "https://www1.nfe.fazenda.gov.br"
	testURL       = "https://hom1.nfe.fazenda.gov.br"
	servicePath   = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx"
	soap          = scheme + "//schemas.xmlsoap.org/soap/envelope/"
	wsdl          = scheme + "//www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe"
	envelope      = `<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="` + soap + `"><soap:Body>` +
		`<nfeDistDFeInteresse xmlns="` + wsdl + `"><nfeDadosMsg>` +
		`<distDFeInt xmlns="` + nfe + `" versao="1.01">%s</distDFeInt>` +
		`</nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>`

	ruleFields = "receivedInvoice.R3"
	ruleReply  = "receivedInvoice.R6"

	taxIdField    = "taxId"
	afterField    = "afterNsu"
	serverCaField = "serverCaPem"
	queryField    = "key"

	pageSize = 50
	maxReply = 16 << 20 // receivedInvoice.R4
	nsuSize  = 15
)

// Codes of a reply (receivedInvoice.R6).
const (
	statusNone    = "137"
	statusFound   = "138"
	statusNoKey   = "217"
	statusTooMany = "656"
)

var (
	fakeServer = regexp.MustCompile(`^https://127\.0\.0\.1:[1-9]\d{0,4}/$`)
	stateShape = regexp.MustCompile(`^(1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])$`)
	nsuShape   = regexp.MustCompile(`^\d{1,15}$`)
	digits     = regexp.MustCompile(`^\d+$`)
	statuses   = regexp.MustCompile(`^\d{3}$`)
	refusedPem = regexp.MustCompile(`^(28[0-6]|47[23]|593)$`)
	refusedTax = regexp.MustCompile(`^(489|490)$`)
	refusedKey = regexp.MustCompile(`^(236|61[4-9]|632|64[01]|65[34])$`)
)

// query is one of the three queries: who asks, the argument it is about, its check and its element.
type query struct {
	function string
	// company is nil when there is no request.
	company *Company
	field   string
	value   string
	check   func(function, field, value string) (string, error)
	xml     string
}

// settings is what the options say. roots is nil for the real service.
type settings struct {
	client  *client.Client
	baseURL string
	roots   *x509.CertPool
}

// call is a request that is ready to send.
type call struct {
	client  *client.Client
	baseURL string
	tls     *tls.Config
	body    string
	asked   string
}

// answer is the retDistDFeInt, its documents (none for 137 and 217), and the value asked for.
type answer struct {
	client    *client.Client
	element   *xmltree.Element
	documents []Document
	asked     string
}

// ListSince returns the next documents after an NSU, at most 50. A nil request is invalid_argument.
//
// Keep LastNsu and send it as the next AfterNsu. When HasMore is false, wait one hour: a call before that, or out of
// order, blocks the CNPJ for one hour, and each call during the block starts the hour again. After 60 days without a
// call for a CPF or a base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes until the next
// call never gets one (receivedInvoice.R7).
func ListSince(ctx context.Context, request *ListSinceRequest, opts ...Option) (*Page, error) {
	a, err := ask(ctx, listQuery(request), opts)
	if err != nil {
		return nil, err
	}
	last, top := positionAt(a.element, "ultNSU"), positionAt(a.element, "maxNSU")
	if last == "" || top == "" {
		return nil, badShape(a.client)
	}
	return &Page{
		Documents: a.documents, LastNsu: last, MaxNsu: top,
		// Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
		HasMore: len(a.documents) > 0 && padded(last) < padded(top),
	}, nil
}

// listQuery is the query of ListSince.
func listQuery(request *ListSinceRequest) *query {
	q := &query{
		function: "receivedInvoice.listSince", field: afterField, value: "0", check: nsuOf,
		xml: "<distNSU><ultNSU>%s</ultNSU></distNSU>",
	}
	if request != nil {
		q.company = &request.Company
		if request.AfterNsu != nil {
			q.value = *request.AfterNsu
		}
	}
	return q
}

// GetByNsu returns the document of one NSU, or a nil pointer when there is none. A nil request is invalid_argument.
//
// The service allows 20 calls an hour: count the ones of GetByNsu and GetByKey together (receivedInvoice.R7).
func GetByNsu(ctx context.Context, request *GetByNsuRequest, opts ...Option) (*Document, error) {
	q := query{
		function: "receivedInvoice.getByNsu", field: "nsu", check: nsuOf, xml: "<consNSU><NSU>%s</NSU></consNSU>",
	}
	if request != nil {
		q.company, q.value = &request.Company, request.Nsu
	}
	return askOne(ctx, &q, opts, func(document *Document, asked string) bool {
		// Compared as numbers: 7 is 000000000000007.
		return document.Nsu == nil || (digits.MatchString(*document.Nsu) &&
			strings.TrimLeft(*document.Nsu, "0") == strings.TrimLeft(asked, "0"))
	})
}

// GetByKey returns the invoice of one key, or a nil pointer when there is none. A nil request is invalid_argument.
//
// The service allows 20 calls an hour: count the ones of GetByNsu and GetByKey together (receivedInvoice.R7).
func GetByKey(ctx context.Context, request *GetByKeyRequest, opts ...Option) (*Document, error) {
	q := query{
		function: "receivedInvoice.getByKey", field: queryField, check: askedKeyOf,
		xml: "<consChNFe><chNFe>%s</chNFe></consChNFe>",
	}
	if request != nil {
		q.company, q.value = &request.Company, request.Key
	}
	return askOne(ctx, &q, opts, func(document *Document, asked string) bool {
		return document.Key == nil || *document.Key == asked
	})
}

// askOne is the document of a query about one, or nil. One that says it is another is upstream (receivedInvoice.R6).
func askOne(ctx context.Context, q *query, opts []Option, same func(*Document, string) bool) (*Document, error) {
	a, err := ask(ctx, q, opts)
	if err != nil {
		return nil, err
	}
	var found *Document
	if len(a.documents) > 0 {
		found = &a.documents[0]
		if !same(found, a.asked) {
			return nil, badShape(a.client)
		}
	}
	return found, nil
}

// ask sends one query and reads the reply (receivedInvoice.R4, receivedInvoice.R6).
func ask(ctx context.Context, q *query, opts []Option) (*answer, error) {
	ready, err := prepare(ctx, q, opts)
	if err != nil {
		return nil, err
	}
	c := ready.client.Secured(ready.baseURL, ready.tls)
	reply, err := c.Send(ctx, &client.Request{
		Path: servicePath, XML: ready.body, SOAPAction: wsdl + "/nfeDistDFeInteresse", MaxBody: maxReply,
	})
	if err != nil {
		return nil, err
	}
	if reply.Status != http.StatusOK {
		return nil, c.Error(apis.KindUpstream, ruleReply, fmt.Sprintf("HTTP %d", reply.Status))
	}
	element, documents, err := read(c, q.field, string(reply.Body))
	if err != nil {
		return nil, err
	}
	return &answer{client: c, element: element, documents: documents, asked: ready.asked}, nil
}

// prepare checks the options, then the request and its fields in their order (receivedInvoice.R3). It sends nothing.
func prepare(ctx context.Context, q *query, opts []Option) (*call, error) {
	set, err := settingsOf(ctx, q.function, opts)
	if err != nil {
		return nil, err
	}
	if q.company == nil {
		return nil, client.Refuse(q.function, apis.KindInvalidArgument, "request", ruleFields, "request is nil")
	}
	company := *q.company
	ready, err := check(q, &company)
	if err != nil {
		return nil, err
	}
	ready.client = set.client
	if set.roots != nil {
		ready.baseURL = set.baseURL
	}
	// It needs two fields, so it comes after all of them (C-SIG-12).
	ready.tls, err = tlsOf(q.function, &company, set.roots)
	if err != nil {
		return nil, err
	}
	return ready, nil
}

// check checks the fields one by one, and gives the address of the environment, the body and the value asked for. Each
// value has passed a pattern of digits and capital letters: none needs an escape.
func check(q *query, company *Company) (*call, error) {
	if err := checkPems(q.function, company); err != nil {
		return nil, err
	}
	taxId, err := taxIdOf(q.function, company.TaxId.reveal())
	if err != nil {
		return nil, err
	}
	asked, err := q.check(q.function, q.field, q.value)
	if err != nil {
		return nil, err
	}
	baseURL, place, err := placeOf(q.function, company)
	if err != nil {
		return nil, err
	}
	content := place + taxId + fmt.Sprintf(q.xml, asked)
	return &call{baseURL: baseURL, body: fmt.Sprintf(envelope, content), asked: asked}, nil
}

// settingsOf checks the options: the address is one of a closed list (receivedInvoice.R1).
func settingsOf(ctx context.Context, function string, opts []Option) (*settings, error) {
	config, root := split(opts)
	c, err := client.New(ctx, function, productionURL, []apis.Option{func(c *apis.Config) { *c = config }})
	if err != nil {
		return nil, err
	}
	if config.BaseURL != nil && !fakeServer.MatchString(*config.BaseURL) {
		return nil, badAddress(function, "baseUrl", "baseUrl must be https://127.0.0.1:<port>/")
	}
	if (config.BaseURL == nil) != (root == nil) {
		return nil, badAddress(function, serverCaField, "baseUrl and serverCaPem go together")
	}
	if root == nil {
		return &settings{client: c}, nil
	}
	certificates, err := certificatesOf(*root)
	if err != nil {
		return nil, badAddress(function, serverCaField, "serverCaPem must be a certificate in PEM")
	}
	roots := x509.NewCertPool()
	for _, certificate := range certificates {
		roots.AddCert(certificate)
	}
	return &settings{client: c, baseURL: strings.TrimSuffix(*config.BaseURL, "/"), roots: roots}, nil
}

// split runs each option once, so the address checked is the one used, and gives the client options and the roots.
func split(opts []Option) (config apis.Config, root *string) {
	for _, opt := range opts {
		if ca, ok := opt.(serverCaOption); ok {
			root = (*string)(&ca)
		} else if opt != nil {
			opt.Apply(&config)
		}
	}
	return config, root
}

func badAddress(function, field, message string) error {
	return client.Refuse(function, apis.KindInvalidArgument, field, ruleAddress, message)
}

// checkPems checks that the certificate and the key can be read (receivedInvoice.R2).
func checkPems(function string, company *Company) error {
	if _, err := certificatesOf(company.CertificatePem.reveal()); err != nil {
		return client.Refuse(function, apis.KindInvalidArgument, certificateField, ruleCertificate,
			"certificatePem must be certificates in PEM")
	}
	if checkKey(company.PrivateKeyPem.reveal()) != nil {
		return client.Refuse(function, apis.KindInvalidArgument, keyField, ruleCertificate,
			"privateKeyPem must be a key in PEM, not encrypted")
	}
	return nil
}

// taxIdOf is the CNPJ or CPF element (receivedInvoice.R3).
func taxIdOf(function, value string) (string, error) {
	// The check digits of an all-zero CNPJ are right, but no company has it.
	if cnpj, ok := docnumber.CnpjOf(value); ok && strings.Trim(cnpj, "0") != "" {
		return "<CNPJ>" + cnpj + "</CNPJ>", nil
	}
	if cpf, ok := docnumber.CpfOf(value); ok {
		return "<CPF>" + cpf + "</CPF>", nil
	}
	return "", client.Refuse(function, apis.KindInvalidInput, taxIdField, ruleFields,
		"taxId is not a valid CNPJ or CPF")
}

// placeOf is the address of the environment, and the tpAmb and cUFAutor elements (receivedInvoice.R1, R3).
func placeOf(function string, company *Company) (baseURL, xml string, err error) {
	switch company.Environment {
	case "", Production:
		baseURL, xml = productionURL, "<tpAmb>1</tpAmb>"
	case Test:
		baseURL, xml = testURL, "<tpAmb>2</tpAmb>"
	default:
		return "", "", client.Refuse(function, apis.KindInvalidArgument, "environment", ruleAddress,
			"environment must be production or test")
	}
	if company.StateCode == nil {
		return baseURL, xml, nil
	}
	state := *company.StateCode
	if !stateShape.MatchString(state) {
		return "", "", client.Refuse(function, apis.KindInvalidArgument, "stateCode", ruleFields,
			"stateCode must be the IBGE code of a state")
	}
	return baseURL, xml + "<cUFAutor>" + state + "</cUFAutor>", nil
}

// nsuOf is an NSU with its 15 digits (receivedInvoice.R3).
func nsuOf(function, field, value string) (string, error) {
	if !nsuShape.MatchString(value) {
		return "", client.Refuse(function, apis.KindInvalidArgument, field, ruleFields,
			field+" must be text of 1 to 15 digits")
	}
	return padded(value), nil
}

func padded(nsu string) string {
	return strings.Repeat("0", nsuSize-len(nsu)) + nsu
}

// askedKeyOf is an NF-e key of model 55 (receivedInvoice.R3).
func askedKeyOf(function, field, value string) (string, error) {
	key, ok := docnumber.NfeKeyOf(value)
	if !ok || key[20:22] != "55" {
		return "", client.Refuse(function, apis.KindInvalidInput, field, ruleFields,
			"key is not a valid key of model 55")
	}
	return key, nil
}
