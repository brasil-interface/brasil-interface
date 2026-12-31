package receivedinvoice

import (
	"fmt"
	"log/slog"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
)

const hidden = "[hidden]"

// Secret is a text that fmt, slog and encoding/json hide, on its own or in a request (receivedInvoice.R10). Convert
// with Secret(text) and string(secret). The verbs %p and %w, which do not fit a text, show it.
type Secret string

// Format prints a fixed text for every verb.
func (Secret) Format(f fmt.State, _ rune) {
	_, _ = f.Write([]byte(hidden))
}

// LogValue is a fixed text for slog.
func (Secret) LogValue() slog.Value {
	return slog.StringValue(hidden)
}

// MarshalText is a fixed text for encoding/json, which the JSON handler of slog uses for a whole request.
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
