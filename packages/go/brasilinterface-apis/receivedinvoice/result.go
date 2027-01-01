package receivedinvoice

// Page is the answer of ListSince (receivedInvoice.R7).
type Page struct {
	// Documents are at most 50, in the order sent.
	Documents []Document `json:"documents"`
	// LastNsu is to keep, and to send as the next AfterNsu.
	LastNsu string `json:"lastNsu"`
	MaxNsu  string `json:"maxNsu"`
	// HasMore false means to wait one hour before the next call: an earlier one blocks the CNPJ.
	HasMore bool `json:"hasMore"`
}

// DocumentType is what a document is.
type DocumentType string

// The document types. TypeUnreadable is a document that could not be read. Its NSU still counts.
const (
	TypeInvoice        DocumentType = "invoice"
	TypeInvoiceSummary DocumentType = "invoiceSummary"
	TypeEvent          DocumentType = "event"
	TypeEventSummary   DocumentType = "eventSummary"
	TypeOther          DocumentType = "other"
	TypeUnreadable     DocumentType = "unreadable"
)

// Document is one document. Its XML signature is not checked (receivedInvoice.R9).
type Document struct {
	Nsu *string `json:"nsu"`
	// Schema is the one the service names, e.g. resNFe_v1.01.xsd.
	Schema *string      `json:"schema"`
	Type   DocumentType `json:"type"`
	// XML is the text as sent, to store. It is nil for bad base64, gzip or UTF-8, or a text over 1 MiB.
	XML *string `json:"xml"`
	// Key is the NF-e key, or nil when the document has none of the right shape.
	Key *string `json:"key"`
	// Invoice is nil when a field of it, Status apart, is absent, empty or comes twice.
	Invoice *InvoiceSummary `json:"invoice"`
	// Event is nil when a field of it is absent, empty or comes twice.
	Event *EventSummary `json:"event"`
}

// InvoiceStatus is the status of an invoice.
type InvoiceStatus string

// The statuses.
const (
	StatusAuthorized InvoiceStatus = "authorized"
	StatusDenied     InvoiceStatus = "denied"
	StatusCancelled  InvoiceStatus = "cancelled"
)

// InvoiceSummary is the main fields of an invoice, as sent.
type InvoiceSummary struct {
	IssuerTaxId string `json:"issuerTaxId"`
	IssuerName  string `json:"issuerName"`
	IssuedAt    string `json:"issuedAt"`
	Total       string `json:"total"`
	// Status is nil when the document does not say one of the three.
	Status *InvoiceStatus `json:"status"`
}

// EventSummary is the main fields of an event, as sent.
type EventSummary struct {
	Code        string `json:"code"`
	Sequence    string `json:"sequence"`
	Description string `json:"description"`
	OccurredAt  string `json:"occurredAt"`
	Protocol    string `json:"protocol"`
}
