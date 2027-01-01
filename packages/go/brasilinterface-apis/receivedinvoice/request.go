package receivedinvoice

import (
	"fmt"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
)

const hidden = "[hidden]"

// Secret is a text that fmt, slog and encoding/json hide, on its own or in a request (receivedInvoice.R10). Make one
// with NewSecret. encoding/gob refuses it. The zero value is an empty text.
type Secret struct {
	// A pointer: fmt does not call Format for %p and %w, and shows the fields, where a pointer is an address.
	text *string
}

// NewSecret hides a text.
func NewSecret(text string) Secret {
	return Secret{&text}
}

func (s Secret) reveal() string {
	if s.text == nil {
		return ""
	}
	return *s.text
}

func (s Secret) pem() []byte {
	return []byte(withoutMark(s.reveal()))
}

// Format prints a fixed text for every verb.
func (Secret) Format(f fmt.State, _ rune) {
	_, _ = f.Write([]byte(hidden))
}

// MarshalText is a fixed text for encoding/json, and for the handlers of slog.
func (Secret) MarshalText() ([]byte, error) {
	return []byte(hidden), nil
}

// Environment is the service to ask. Empty is Production.
type Environment string

// The environments.
const (
	Production Environment = "production"
	Test       Environment = "test"
)

// Company is what every request needs.
type Company struct {
	// CertificatePem is the certificate of the company or person in PEM, then any others of its chain.
	CertificatePem Secret
	// PrivateKeyPem is the key of the certificate in PEM, not encrypted. Keep it as you keep a password.
	PrivateKeyPem Secret
	// TaxId is the CNPJ, letters included, or the CPF to read for, with or without its mask.
	TaxId       Secret
	Environment Environment
	// StateCode is the IBGE code of a state, e.g. 35, or nil.
	StateCode *string
}

// ListSinceRequest is the input of ListSince.
type ListSinceRequest struct {
	Company
	// AfterNsu is the LastNsu of the page before. Nil is 0, the start.
	AfterNsu *string
}

// GetByNsuRequest is the input of GetByNsu.
type GetByNsuRequest struct {
	Company
	Nsu string
}

// GetByKeyRequest is the input of GetByKey.
type GetByKeyRequest struct {
	Company
	// Key is an NF-e key, of model 55.
	Key string
}

// Option is an option of the functions here: a client option (an apis.Option), or WithServerCaPem.
type Option interface {
	Apply(*apis.Config)
}

// serverCaOption is WithServerCaPem: the roots, and no client option.
type serverCaOption string

// Apply sets no client option; the functions here read the roots.
func (serverCaOption) Apply(*apis.Config) {}

// WithServerCaPem sets the only roots trusted for a fake server, in PEM. It goes with
// apis.WithBaseUrl("https://127.0.0.1:<port>/"), and neither goes without the other (receivedInvoice.R1).
func WithServerCaPem(v string) Option {
	return serverCaOption(v)
}
