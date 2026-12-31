package receivedinvoice

import (
	"strings"
	"time"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/xmltree"
)

// read is the answer in a SOAP reply and its documents, or its error (receivedInvoice.R5, receivedInvoice.R6). field is
// the argument the query is about.
func read(c *client.Client, field, text string) (*xmltree.Element, []Document, error) {
	root, ok := xmltree.Parse(text, maxReplyTags)
	if !ok || !root.Is(soap, "Envelope") {
		return nil, nil, badShape(c)
	}
	found := root.At(soap, "Body").
		At(wsdl, "nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult").
		At(nfe, "retDistDFeInt")
	status := textAt(found, statusName)
	switch {
	case !statuses.MatchString(status):
		return nil, nil, badShape(c)
	case status == statusTooMany: // it counts whatever else is wrong: the caller must wait
		return nil, nil, tooMany(c, field, found)
	case comesTwice(found, "ultNSU", "maxNSU", "loteDistDFeInt"):
		return nil, nil, badShape(c)
	// A list has no "none", and it sends no key, so a 217 there is no answer to it.
	case status == statusNone, status == statusNoKey && field != afterField:
		return found, []Document{}, nil
	case status != statusFound:
		return nil, nil, refusal(c, field, status)
	}
	documents, ok := documentsOf(found.At(nfe, "loteDistDFeInt"), field)
	if !ok {
		return nil, nil, badShape(c)
	}
	return found, documents, nil
}

// documentsOf reads the documents of a batch, or gives false when there is none or more than the query can have.
func documentsOf(batch *xmltree.Element, field string) ([]Document, bool) {
	if batch == nil {
		return nil, false
	}
	most := 1
	if field == afterField {
		most = pageSize
	}
	zipped := batch.Children(nfe, "docZip")
	if len(zipped) == 0 || len(zipped) > most {
		return nil, false
	}
	documents := make([]Document, 0, len(zipped))
	for _, each := range zipped {
		documents = append(documents, documentOf(each))
	}
	return documents, true
}

func comesTwice(parent *xmltree.Element, names ...string) bool {
	for _, name := range names {
		if len(parent.Children(nfe, name)) > 1 {
			return true
		}
	}
	return false
}

// positionAt is an NSU of the reply without the XML spaces around it, or empty (receivedInvoice.R6).
func positionAt(found *xmltree.Element, name string) string {
	nsu := strings.Trim(textAt(found, name), xmlSpaces)
	if !nsuShape.MatchString(nsu) {
		return ""
	}
	return nsu
}

// badShape is the error of a reply that is no answer.
func badShape(c *client.Client) error {
	return c.Error(apis.KindUpstream, ruleReply, "the reply does not have the expected shape")
}

// tooMany is the error of a 656. A caller of ListSince who lost the position starts again from the one it has
// (NT 2014.002, 3.11.4.1).
func tooMany(c *client.Client, field string, found *xmltree.Element) error {
	message := "cStat 656: too many queries, wait one hour"
	if last := positionAt(found, "ultNSU"); field == afterField && last != "" {
		message += "; the last NSU is " + last
	}
	refused := c.Error(apis.KindRateLimited, ruleReply, message)
	wait := time.Hour
	refused.RetryAfter = &wait
	return refused
}

// refusal is the error of a cStat, in our own words: the server's may quote the request (receivedInvoice.R6). A code
// about an argument that the function does not have is no answer to it.
func refusal(c *client.Client, field, status string) error {
	kind, about, what := apis.KindUpstream, "", "the query was refused"
	switch {
	case refusedPem.MatchString(status):
		kind, what = apis.KindAuth, "the certificate was refused"
	case refusedTax.MatchString(status):
		kind, about, what = apis.KindInvalidInput, taxIdField, "the taxId was refused"
	case status == "589" && field != queryField:
		kind, about, what = apis.KindInvalidInput, field, "the NSU is over the last one"
	case refusedKey.MatchString(status) && field == queryField:
		kind, about, what = apis.KindInvalidInput, field, "no invoice is given for this key"
	default: // no answer to this query
	}
	refused := c.Error(kind, ruleReply, "cStat "+status+": "+what)
	refused.Field = about
	return refused
}
