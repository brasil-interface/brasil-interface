package receivedinvoice

import (
	"bytes"
	"compress/gzip"
	"encoding/base64"
	"io"
	"regexp"
	"slices"
	"strings"
	"unicode/utf8"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/xmltree"
)

const (
	// scheme starts the namespaces. They are names, and nothing is opened there.
	scheme = "http:"
	// nfe is the namespace of the reply and of every document.
	nfe         = scheme + "//www.portalfiscal.inf.br/nfe"
	maxDocument = 1 << 20 // bytes after gzip (receivedInvoice.R4)
	xmlSpaces   = " \t\r\n"

	// The most "<" that are read (receivedInvoice.R5).
	maxReplyTags    = 1000
	maxDocumentTags = 150_000
)

// Names the documents and the reply share.
const (
	keyName    = "chNFe"
	statusName = "cStat"
	eventName  = "infEvento"
)

var keyShape = regexp.MustCompile(`^\d{6}[0-9A-Z]{12}\d{26}$`)

// protocolStatus is by the cStat of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
var protocolStatus = map[string]InvoiceStatus{
	"100": StatusAuthorized, "150": StatusAuthorized,
	"101": StatusCancelled, "151": StatusCancelled,
	"110": StatusDenied, "301": StatusDenied, "302": StatusDenied, "303": StatusDenied,
}

// summaryStatus is by the cSitNFe of a summary: NT 2014.002, 3.11.1.
var summaryStatus = map[string]InvoiceStatus{"1": StatusAuthorized, "2": StatusDenied, "3": StatusCancelled}

// documentOf is the document of a docZip. One that cannot be read is TypeUnreadable, and no error (receivedInvoice.R8).
func documentOf(zipped *xmltree.Element) Document {
	document := Document{
		Nsu: zipped.Attribute("NSU"), Schema: zipped.Attribute("schema"), Type: TypeUnreadable,
	}
	text, ok := unzipped(zipped.Text())
	if !ok {
		return document
	}
	document.XML = &text
	root, ok := xmltree.Parse(text, maxDocumentTags)
	if !ok {
		return document
	}
	document.Type = TypeOther
	switch {
	case root.Is(nfe, "nfeProc"):
		readInvoice(&document, root)
	case root.Is(nfe, "resNFe"):
		readInvoiceSummary(&document, root)
	case root.Is(nfe, "procEventoNFe"):
		readEvent(&document, root)
	case root.Is(nfe, "resEvento"):
		readEventSummary(&document, root)
	default: // another document
	}
	return document
}

func readInvoice(document *Document, root *xmltree.Element) {
	info := root.At(nfe, "NFe", "infNFe")
	issuer := info.At(nfe, "emit")
	document.Type = TypeInvoice
	if info != nil {
		if id := info.Attribute("Id"); id != nil && strings.HasPrefix(*id, "NFe") {
			document.Key = keyOf((*id)[len("NFe"):])
		}
	}
	document.Invoice = invoiceOf(&InvoiceSummary{
		IssuerTaxId: taxIdAt(issuer),
		IssuerName:  textAt(issuer, "xNome"),
		IssuedAt:    textAt(info, "ide", "dhEmi"),
		Total:       textAt(info, "total", "ICMSTot", "vNF"),
		Status:      statusOf(protocolStatus, textAt(root, "protNFe", "infProt", statusName)),
	})
}

func readInvoiceSummary(document *Document, root *xmltree.Element) {
	document.Type = TypeInvoiceSummary
	document.Key = keyOf(textAt(root, keyName))
	document.Invoice = invoiceOf(&InvoiceSummary{
		IssuerTaxId: taxIdAt(root),
		IssuerName:  textAt(root, "xNome"),
		IssuedAt:    textAt(root, "dhEmi"),
		Total:       textAt(root, "vNF"),
		Status:      statusOf(summaryStatus, textAt(root, "cSitNFe")),
	})
}

func readEvent(document *Document, root *xmltree.Element) {
	info := root.At(nfe, "evento", eventName)
	document.Type = TypeEvent
	document.Key = keyOf(textAt(info, keyName))
	document.Event = eventOf(&EventSummary{
		Code:        textAt(info, "tpEvento"),
		Sequence:    textAt(info, "nSeqEvento"),
		Description: textAt(info, "detEvento", "descEvento"),
		OccurredAt:  textAt(info, "dhEvento"),
		// The protocol of the event itself: detEvento may have the one of the invoice.
		Protocol: textAt(root, "retEvento", eventName, "nProt"),
	})
}

func readEventSummary(document *Document, root *xmltree.Element) {
	document.Type = TypeEventSummary
	document.Key = keyOf(textAt(root, keyName))
	document.Event = eventOf(&EventSummary{
		Code:        textAt(root, "tpEvento"),
		Sequence:    textAt(root, "nSeqEvento"),
		Description: textAt(root, "xEvento"),
		OccurredAt:  textAt(root, "dhEvento"),
		Protocol:    textAt(root, "nProt"),
	})
}

// textAt is the text at a path of NF-e elements, or empty when it is absent or comes twice.
func textAt(start *xmltree.Element, path ...string) string {
	return start.At(nfe, path...).Text()
}

// taxIdAt is the CNPJ or the CPF. A layout has one of them, so both is a field that comes twice.
func taxIdAt(start *xmltree.Element) string {
	if start == nil || (len(start.Children(nfe, "CNPJ")) > 0 && len(start.Children(nfe, "CPF")) > 0) {
		return ""
	}
	return textAt(start, "CNPJ") + textAt(start, "CPF")
}

// keyOf is a key, or nil for a text of another shape (receivedInvoice.R8).
func keyOf(text string) *string {
	if !keyShape.MatchString(text) {
		return nil
	}
	return &text
}

func statusOf(statuses map[string]InvoiceStatus, code string) *InvoiceStatus {
	status, ok := statuses[code]
	if !ok {
		return nil
	}
	return &status
}

// invoiceOf is the fields of an invoice, or nil when one has no value (receivedInvoice.R9).
func invoiceOf(i *InvoiceSummary) *InvoiceSummary {
	if slices.Contains([]string{i.IssuerTaxId, i.IssuerName, i.IssuedAt, i.Total}, "") {
		return nil
	}
	return i
}

// eventOf is the fields of an event, or nil when one has no value (receivedInvoice.R9).
func eventOf(e *EventSummary) *EventSummary {
	if slices.Contains([]string{e.Code, e.Sequence, e.Description, e.OccurredAt, e.Protocol}, "") {
		return nil
	}
	return e
}

// unzipped is the text of a docZip, or false for bad base64, gzip or UTF-8, or a text over the limit. gzip.Reader reads
// members in a row as one text, and refuses any other byte after the end.
func unzipped(content string) (string, bool) {
	packed := strings.Map(func(r rune) rune {
		if strings.ContainsRune(xmlSpaces, r) {
			return -1
		}
		return r
	}, content)
	zipped, err := base64.StdEncoding.DecodeString(packed)
	if err != nil {
		return "", false
	}
	member, err := gzip.NewReader(bytes.NewReader(zipped))
	if err != nil {
		return "", false
	}
	// It stops at the limit, before a gzip bomb fills the memory.
	text, err := io.ReadAll(io.LimitReader(member, maxDocument+1))
	return string(text), err == nil && len(text) <= maxDocument && utf8.Valid(text)
}
