// Package icpcertificate inspects and verifies ICP-Brasil X.509 certificates offline.
package icpcertificate

import (
	"crypto/rsa"
	"crypto/x509"
	"encoding/asn1"
	"encoding/pem"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"
)

// ErrorKind classifies errors returned by icpcertificate.
type ErrorKind string

const (
	ErrInvalidInput    ErrorKind = "invalid_input"
	ErrInvalidArgument ErrorKind = "invalid_argument"
)

// Error is the structured error returned by icpcertificate functions.
type Error struct {
	Kind     ErrorKind
	Function string
	Message  string
	Rule     string
	Field    string
}

func (e *Error) Error() string {
	return fmt.Sprintf("%s (%s): %s", e.Function, e.Kind, e.Message)
}

// Purpose constrains the allowed certificate usage.
type Purpose string

const (
	PurposeAny        Purpose = "any"
	PurposeSigning    Purpose = "signing"
	PurposeClientAuth Purpose = "clientAuth"
)

// Info describes an inspected ICP-Brasil X.509 certificate.
type Info struct {
	Kind          string
	Cpf           string
	Cnpj          string
	Subject       string
	Issuer        string
	SerialNumber  string
	ValidFrom     string
	ValidUntil    string
	Purposes      []string
	ChainValid    bool
	Revocation    string
	Status        string
	FailureReason string
}

// Options configures Inspect.
type Options struct {
	IntermediatesPem []string
	RootsPem         []string
	Now              string
	Purpose          Purpose
}

var (
	oidSAN        = asn1.ObjectIdentifier{2, 5, 29, 17}
	oidIcpCpf     = asn1.ObjectIdentifier{2, 16, 76, 1, 3, 1}
	oidIcpCnpj    = asn1.ObjectIdentifier{2, 16, 76, 1, 3, 3}
	oidIcpCpfResp = asn1.ObjectIdentifier{2, 16, 76, 1, 3, 4}
	weakSigAlgos  = map[x509.SignatureAlgorithm]bool{
		x509.MD2WithRSA:    true,
		x509.MD5WithRSA:    true,
		x509.SHA1WithRSA:   true,
		x509.DSAWithSHA1:   true,
		x509.ECDSAWithSHA1: true,
	}
)

// maxChainCAs is the most CA certificates allowed between the certificate and the root (icpCertificate.R3).
const maxChainCAs = 3

// Inspect parses a PEM-encoded X.509 certificate, extracts ICP-Brasil holder attributes from SAN otherName OIDs,
// and performs offline RFC 5280 path validation against ICP-Brasil v5/v12 roots (or custom RootsPem).
// Offline checks never return status "valid": they return "chain_ok_revocation_unchecked" with revocation "not_checked".
func Inspect(certPem string, opts *Options) (*Info, error) {
	now := time.Now().UTC()
	purpose := PurposeAny
	var intermediatesPem, rootsPem []string
	if opts != nil {
		if opts.Purpose != "" {
			switch opts.Purpose {
			case PurposeAny, PurposeSigning, PurposeClientAuth:
				purpose = opts.Purpose
			default:
				return nil, &Error{
					Kind: ErrInvalidArgument, Function: "icpCertificate.inspect",
					Message: "unsupported purpose", Rule: "icpCertificate.R5", Field: "purpose",
				}
			}
		}
		if opts.Now != "" {
			parsed, err := time.Parse("2006-01-02", opts.Now)
			if err != nil {
				return nil, &Error{
					Kind: ErrInvalidArgument, Function: "icpCertificate.inspect",
					Message: "now must be YYYY-MM-DD", Rule: "C-SIG-10", Field: "now",
				}
			}
			now = parsed.UTC()
		}
		intermediatesPem = opts.IntermediatesPem
		rootsPem = opts.RootsPem
	}

	cert, err := parseOneCert(certPem)
	if err != nil {
		return nil, &Error{
			Kind: ErrInvalidInput, Function: "icpCertificate.inspect",
			Message: "invalid PEM certificate", Rule: "icpCertificate.R1",
		}
	}

	kind, cpf, cnpj := extractIcpHolder(cert)
	purposes := extractPurposes(cert)
	chainValid, reason := verifyChain(cert, intermediatesPem, rootsPem, now, purpose)
	status := "invalid"
	if chainValid {
		status = "chain_ok_revocation_unchecked"
	}

	return &Info{
		Kind:          kind,
		Cpf:           cpf,
		Cnpj:          cnpj,
		Subject:       cert.Subject.String(),
		Issuer:        cert.Issuer.String(),
		SerialNumber:  cert.SerialNumber.Text(16),
		ValidFrom:     cert.NotBefore.UTC().Format("2006-01-02"),
		ValidUntil:    cert.NotAfter.UTC().Format("2006-01-02"),
		Purposes:      purposes,
		ChainValid:    chainValid,
		Revocation:    "not_checked",
		Status:        status,
		FailureReason: reason,
	}, nil
}

func parseOneCert(pemText string) (*x509.Certificate, error) {
	block, _ := pem.Decode([]byte(pemText))
	if block == nil || block.Type != "CERTIFICATE" {
		return nil, errors.New("no CERTIFICATE PEM block")
	}
	return x509.ParseCertificate(block.Bytes)
}

func verifyChain(cert *x509.Certificate, intermediatesPem, rootsPem []string, now time.Time, purpose Purpose) (bool, string) {
	if weakSigAlgos[cert.SignatureAlgorithm] {
		return false, "weak_algorithm"
	}
	if rsaPub, ok := cert.PublicKey.(*rsa.PublicKey); ok && rsaPub.N.BitLen() < 2048 {
		return false, "weak_algorithm"
	}
	if len(cert.UnhandledCriticalExtensions) > 0 {
		return false, "unknown_critical_extension"
	}
	if !matchesPurpose(cert, purpose) {
		return false, "wrong_purpose"
	}
	if now.Before(cert.NotBefore) {
		return false, "not_yet_valid"
	}
	if now.After(cert.NotAfter) {
		return false, "expired"
	}

	roots := x509.NewCertPool()
	if len(rootsPem) > 0 {
		for _, r := range rootsPem {
			if !roots.AppendCertsFromPEM([]byte(r)) {
				return false, "invalid_chain"
			}
		}
	} else {
		for _, r := range defaultRootsPem {
			roots.AppendCertsFromPEM([]byte(r))
		}
	}

	intermediates := x509.NewCertPool()
	for _, im := range intermediatesPem {
		intermediates.AppendCertsFromPEM([]byte(im))
	}

	vopts := x509.VerifyOptions{
		Roots:         roots,
		Intermediates: intermediates,
		CurrentTime:   now,
		KeyUsages:     []x509.ExtKeyUsage{x509.ExtKeyUsageAny},
	}
	if purpose == PurposeClientAuth {
		vopts.KeyUsages = []x509.ExtKeyUsage{x509.ExtKeyUsageClientAuth}
	}

	chains, err := cert.Verify(vopts)
	if err != nil {
		var insecure x509.InsecureAlgorithmError
		if errors.As(err, &insecure) || strings.Contains(err.Error(), "SHA1") || strings.Contains(err.Error(), "insecure") {
			return false, "weak_algorithm"
		}
		var unknown x509.UnknownAuthorityError
		// crypto/x509 stops after 100 signature checks, with an error that has no type of its own.
		if errors.As(err, &unknown) || strings.Contains(err.Error(), "signature check attempts limit") {
			return false, "unknown_root"
		}
		var invalid x509.CertificateInvalidError
		if errors.As(err, &invalid) && invalid.Reason == x509.Expired {
			return false, "expired"
		}
		return false, "invalid_chain"
	}
	chains = slices.DeleteFunc(chains, func(chain []*x509.Certificate) bool {
		return len(chain) > maxChainCAs+2 // the certificate, the CAs and the root
	})
	if len(chains) == 0 {
		return false, "unknown_root"
	}
	for _, chain := range chains {
		for i, c := range chain {
			isRoot := i == len(chain)-1
			if !isRoot && weakSigAlgos[c.SignatureAlgorithm] {
				return false, "weak_algorithm"
			}
			if rsaPub, ok := c.PublicKey.(*rsa.PublicKey); ok && rsaPub.N.BitLen() < 2048 {
				return false, "weak_algorithm"
			}
		}
	}
	return true, ""
}

func matchesPurpose(cert *x509.Certificate, purpose Purpose) bool {
	switch purpose {
	case PurposeAny:
		return true
	case PurposeSigning:
		return cert.KeyUsage&(x509.KeyUsageDigitalSignature|x509.KeyUsageContentCommitment) != 0
	case PurposeClientAuth:
		if cert.KeyUsage&x509.KeyUsageDigitalSignature == 0 {
			return false
		}
		for _, eku := range cert.ExtKeyUsage {
			if eku == x509.ExtKeyUsageClientAuth {
				return true
			}
		}
		return false
	default:
		return false
	}
}

func extractPurposes(cert *x509.Certificate) []string {
	out := []string{}
	if cert.KeyUsage&x509.KeyUsageDigitalSignature != 0 {
		out = append(out, "digitalSignature")
	}
	if cert.KeyUsage&x509.KeyUsageContentCommitment != 0 {
		out = append(out, "contentCommitment")
	}
	for _, eku := range cert.ExtKeyUsage {
		if eku == x509.ExtKeyUsageClientAuth {
			out = append(out, "clientAuth")
		}
	}
	return out
}

type otherName struct {
	TypeID asn1.ObjectIdentifier
	Value  asn1.RawValue `asn1:"tag:0,explicit"`
}

func extractIcpHolder(cert *x509.Certificate) (string, string, string) {
	var cpf, cpfResp, cnpj string
	for _, ext := range cert.Extensions {
		if !ext.Id.Equal(oidSAN) {
			continue
		}
		var seq asn1.RawValue
		if _, err := asn1.Unmarshal(ext.Value, &seq); err != nil {
			continue
		}
		rest := seq.Bytes
		for len(rest) > 0 {
			var elem asn1.RawValue
			var err error
			rest, err = asn1.Unmarshal(rest, &elem)
			if err != nil {
				break
			}
			if elem.Class != asn1.ClassContextSpecific || elem.Tag != 0 {
				continue
			}
			var on otherName
			if _, err := asn1.UnmarshalWithParams(elem.FullBytes, &on, "tag:0"); err != nil {
				continue
			}
			val := decodeAsn1String(on.Value.Bytes)
			if (on.TypeID.Equal(oidIcpCpf) || on.TypeID.Equal(oidIcpCpfResp)) && len(val) >= 19 {
				cand := val[8:19]
				if isDigits(cand, 11) {
					if on.TypeID.Equal(oidIcpCpf) {
						cpf = cand
					} else {
						cpfResp = cand
					}
				}
			} else if on.TypeID.Equal(oidIcpCnpj) {
				up := strings.ToUpper(val)
				if isAlnumCnpj(up) {
					cnpj = up
				}
			}
		}
	}
	if cpf == "" {
		cpf = cpfResp
	}
	if cnpj != "" {
		return "eCNPJ", cpf, cnpj
	}
	if cpf != "" {
		return "eCPF", cpf, ""
	}
	return "other", "", ""
}

func decodeAsn1String(raw []byte) string {
	var inner asn1.RawValue
	if _, err := asn1.Unmarshal(raw, &inner); err == nil {
		return strings.TrimSpace(string(inner.Bytes))
	}
	return strings.TrimSpace(string(raw))
}

func isDigits(s string, n int) bool {
	if len(s) != n {
		return false
	}
	for i := 0; i < n; i++ {
		if s[i] < '0' || s[i] > '9' {
			return false
		}
	}
	return true
}

func isAlnumCnpj(s string) bool {
	if len(s) != 14 {
		return false
	}
	for i := 0; i < 12; i++ {
		c := s[i]
		if !((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z')) {
			return false
		}
	}
	return s[12] >= '0' && s[12] <= '9' && s[13] >= '0' && s[13] <= '9'
}
