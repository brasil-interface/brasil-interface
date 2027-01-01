// Package icpcertificate inspects and verifies ICP-Brasil X.509 certificates offline.
package icpcertificate

import (
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
	"encoding/pem"
	"errors"
	"fmt"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode/utf8"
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
	oidSAN              = asn1.ObjectIdentifier{2, 5, 29, 17}
	oidKeyUsage         = asn1.ObjectIdentifier{2, 5, 29, 15}
	oidBasicConstraints = asn1.ObjectIdentifier{2, 5, 29, 19}
	oidNameConstraints  = asn1.ObjectIdentifier{2, 5, 29, 30}
	oidEmailAddress     = asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 9, 1}
	oidExtKeyUsage      = asn1.ObjectIdentifier{2, 5, 29, 37}
	oidIcpCpf           = asn1.ObjectIdentifier{2, 16, 76, 1, 3, 1}
	oidIcpCnpj          = asn1.ObjectIdentifier{2, 16, 76, 1, 3, 3}
	oidIcpCpfResp       = asn1.ObjectIdentifier{2, 16, 76, 1, 3, 4}
)

// maxChainCAs is the most CA certificates allowed between the certificate and the root (icpCertificate.R3).
const maxChainCAs = 3

// pemEnd is the last line of the PEM block of a certificate.
const (
	pemBegin = "-----BEGIN CERTIFICATE-----"
	pemEnd   = "-----END CERTIFICATE-----"
)

// maxPemChars is the length of the longest PEM text that is read (icpCertificate.R1).
const maxPemChars = 65_536

// maxIntermediates is the most entries IntermediatesPem can have, and maxIntermediatesChars the most characters they can
// have together (icpCertificate.R1).
const (
	maxIntermediates      = 128
	maxIntermediatesChars = 524_288
)

// signatureLimitError is the text of the crypto/x509 error for its limit of 100 signature checks, which has no type of
// its own. It is compared whole, because other errors can hold a name an attacker chose.
const signatureLimitError = "x509: signature check attempts limit reached while verifying certificate chain"

// Values of icpCertificate.R2. Only spaces are dropped around them, and the eight characters before the CPF are printable
// ASCII, so another character in front never shifts the digits.
var (
	cpfValue  = regexp.MustCompile(`^ *[\x21-\x7e][\x20-\x7e]{7}([0-9]{11})`)
	cnpjValue = regexp.MustCompile(`^ *([0-9A-Za-z]{12}[0-9]{2}) *$`)
)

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
			if err != nil || parsed.Year() < 1 {
				return nil, &Error{
					Kind: ErrInvalidArgument, Function: "icpCertificate.inspect",
					Message: "now must be YYYY-MM-DD", Rule: "C-SIG-10", Field: "now",
				}
			}
			now = parsed.UTC()
		}
		intermediatesPem = opts.IntermediatesPem
		chars := 0
		for _, pemText := range intermediatesPem {
			chars += utf8.RuneCountInString(pemText)
		}
		if len(intermediatesPem) > maxIntermediates || chars > maxIntermediatesChars {
			return nil, &Error{
				Kind: ErrInvalidArgument, Function: "icpCertificate.inspect",
				Message: "intermediatesPem too long", Rule: "icpCertificate.R1", Field: "intermediatesPem",
			}
		}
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

// parseOneCert reads the first PEM block. pem.Decode would skip a malformed one and read the next.
func parseOneCert(pemText string) (*x509.Certificate, error) {
	if utf8.RuneCountInString(pemText) > maxPemChars {
		return nil, errors.New("PEM text too long")
	}
	start := strings.Index(pemText, "-----BEGIN ")
	if start < 0 {
		return nil, errors.New("no PEM block")
	}
	first, _, found := strings.Cut(pemText[start:], pemEnd)
	if !found || !strings.HasPrefix(first, pemBegin) || strings.LastIndex(first, "-----BEGIN ") != 0 {
		return nil, errors.New("the first PEM block is not a certificate")
	}
	block, _ := pem.Decode([]byte(first + pemEnd))
	if block == nil || block.Type != "CERTIFICATE" {
		return nil, errors.New("no CERTIFICATE PEM block")
	}
	return x509.ParseCertificate(block.Bytes)
}

func verifyChain(cert *x509.Certificate, intermediatesPem, rootsPem []string, now time.Time, purpose Purpose) (bool, string) {
	if !signatureAllowed(cert) || !keyAllowed(cert) {
		return false, "weak_algorithm"
	}
	if len(cert.UnhandledCriticalExtensions) > 0 {
		return false, "invalid_chain"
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

	if len(rootsPem) == 0 {
		rootsPem = defaultRootsPem
	}
	roots := x509.NewCertPool()
	var rootCerts []*x509.Certificate
	for _, r := range rootsPem {
		root, err := parseOneCert(r)
		if err != nil {
			return false, "invalid_chain"
		}
		roots.AddCert(root)
		rootCerts = append(rootCerts, root)
	}

	intermediates := x509.NewCertPool()
	for _, im := range intermediatesPem {
		// A CA outside the list of R3 is left out here, because a huge key takes the search a long time.
		if ca, err := parseOneCert(im); err == nil && signatureAllowed(ca) && keyAllowed(ca) {
			intermediates.AddCert(ca)
		}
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
		var unknown x509.UnknownAuthorityError
		if errors.As(err, &unknown) || err.Error() == signatureLimitError {
			return false, "unknown_root"
		}
		var invalid x509.CertificateInvalidError
		if errors.As(err, &invalid) && invalid.Reason == x509.Expired {
			return false, "expired"
		}
		return false, "invalid_chain"
	}
	chains = slices.DeleteFunc(chains, func(chain []*x509.Certificate) bool {
		// The certificate, the CAs and the root. Both ends are compared byte by byte, whatever the library says.
		return len(chain) > maxChainCAs+2 || !chain[0].Equal(cert) ||
			!slices.ContainsFunc(rootCerts, chain[len(chain)-1].Equal) || !holdsNameConstraints(chain)
	})
	if len(chains) == 0 {
		return false, "unknown_root"
	}
	for _, chain := range chains {
		// The certificate and the CAs were checked before the search. The signature of the root is not checked.
		if !keyAllowed(chain[len(chain)-1]) {
			return false, "weak_algorithm"
		}
	}
	return true, ""
}

// holdsNameConstraints tells whether the x509 package checked every nameConstraints of the CAs (icpCertificate.R3). It
// reads only e-mail, DNS, URI and IP constraints, skips the others when the extension is not critical, and does not
// hold the emailAddress of a subject to an e-mail constraint.
func holdsNameConstraints(chain []*x509.Certificate) bool {
	emailInSubject := false
	for i, cert := range chain[:len(chain)-1] {
		if i > 0 {
			for _, ext := range cert.Extensions {
				if ext.Id.Equal(oidNameConstraints) && !readableNameConstraints(ext.Value) {
					return false
				}
			}
			if emailInSubject && len(cert.PermittedEmailAddresses)+len(cert.ExcludedEmailAddresses) > 0 {
				return false
			}
		}
		emailInSubject = emailInSubject || slices.ContainsFunc(cert.Subject.Names, func(name pkix.AttributeTypeAndValue) bool {
			return name.Type.Equal(oidEmailAddress)
		})
	}
	return true
}

// readableNameConstraints tells whether all constraints are of the types the x509 package reads.
func readableNameConstraints(value []byte) bool {
	var constraints struct {
		Permitted []asn1.RawValue `asn1:"optional,tag:0"`
		Excluded  []asn1.RawValue `asn1:"optional,tag:1"`
	}
	if rest, err := asn1.Unmarshal(value, &constraints); err != nil || len(rest) > 0 {
		return false
	}
	return !slices.ContainsFunc(slices.Concat(constraints.Permitted, constraints.Excluded), func(subtree asn1.RawValue) bool {
		var name asn1.RawValue
		_, err := asn1.Unmarshal(subtree.Bytes, &name)
		// rfc822Name, dNSName, uniformResourceIdentifier and iPAddress of GeneralName.
		return err != nil || !slices.Contains([]int{1, 2, 6, 7}, name.Tag)
	})
}

// hasDataAfter tells whether an extension that decides about signing has data the x509 package does not read.
func hasDataAfter(ext pkix.Extension) bool {
	if !ext.Id.Equal(oidBasicConstraints) {
		var value asn1.RawValue
		rest, err := asn1.Unmarshal(ext.Value, &value)
		return (ext.Id.Equal(oidKeyUsage) || ext.Id.Equal(oidExtKeyUsage)) && (err != nil || len(rest) > 0)
	}
	var fields []asn1.RawValue
	rest, err := asn1.Unmarshal(ext.Value, &fields)
	for _, tag := range []int{asn1.TagBoolean, asn1.TagInteger} { // cA and pathLenConstraint, both optional
		if len(fields) > 0 && fields[0].FullBytes[0] == byte(tag) { // the class and form too
			fields = fields[1:]
		}
	}
	return err != nil || len(rest) > 0 || len(fields) > 0
}

func matchesPurpose(cert *x509.Certificate, purpose Purpose) bool {
	switch purpose {
	case PurposeAny:
		return true
	case PurposeSigning:
		return cert.KeyUsage&(x509.KeyUsageDigitalSignature|x509.KeyUsageContentCommitment) != 0 &&
			!cert.IsCA && !slices.Contains(cert.ExtKeyUsage, x509.ExtKeyUsageServerAuth) &&
			!slices.ContainsFunc(cert.Extensions, hasDataAfter)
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
				return "other", "", ""
			}
			if elem.Class != asn1.ClassContextSpecific || elem.Tag != 0 {
				continue
			}
			var on otherName
			if _, err := asn1.UnmarshalWithParams(elem.FullBytes, &on, "tag:0"); err != nil {
				continue
			}
			val := stringValue(on.Value.Bytes)
			if m := cpfValue.FindStringSubmatch(val); m != nil && on.TypeID.Equal(oidIcpCpf) {
				cpf = m[1]
			} else if m != nil && on.TypeID.Equal(oidIcpCpfResp) {
				cpfResp = m[1]
			} else if m := cnpjValue.FindStringSubmatch(val); m != nil && on.TypeID.Equal(oidIcpCnpj) {
				cnpj = strings.ToUpper(m[1])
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

// stringValue returns the content of a DER value, or "" for a type R2 does not allow.
func stringValue(der []byte) string {
	var value asn1.RawValue
	if _, err := asn1.Unmarshal(der, &value); err != nil || value.Class != asn1.ClassUniversal || value.IsCompound {
		return ""
	}
	switch value.Tag {
	case asn1.TagOctetString, asn1.TagPrintableString, asn1.TagUTF8String, asn1.TagIA5String:
		return string(value.Bytes)
	default:
		return ""
	}
}
