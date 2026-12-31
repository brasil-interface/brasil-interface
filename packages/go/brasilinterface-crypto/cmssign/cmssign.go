// Package cmssign creates detached DER-encoded CMS (PKCS#7) signatures using an A1 PKCS#12 (.pfx/.p12) certificate.
package cmssign

import (
	"crypto/rsa"
	"crypto/x509"
	"encoding/asn1"
	"fmt"
	"slices"
	"strings"

	"github.com/digitorus/pkcs7"
	"software.sslmate.com/src/go-pkcs12"
)

const (
	MaxPfxBytes      = 262144
	MaxPasswordBytes = 1024
)

// Error is a structured error returned by cmsSign.sign.
type Error struct {
	Kind     string
	Function string
	Field    string
	Rule     string
	Message  string
}

func (e *Error) Error() string {
	return fmt.Sprintf("%s (%s): %s", e.Kind, e.Rule, e.Message)
}

// Input holds the inputs for detached CMS signing.
type Input struct {
	Content       []byte
	Pfx           []byte
	Password      string
	HashAlgorithm string // "SHA-256" (default), "SHA-384", "SHA-512"
}

// String redacts Pfx and Password when formatting with %v / %+v / %s.
func (in Input) String() string {
	return fmt.Sprintf("Input{Content:<%d bytes>, Pfx:<redacted>, Password:<redacted>, HashAlgorithm:%q}", len(in.Content), in.HashAlgorithm)
}

// GoString redacts Pfx and Password when formatting with %#v.
func (in Input) GoString() string {
	return in.String()
}

// Signature is the detached DER-encoded CMS SignedData result.
type Signature struct {
	Signature          []byte
	Format             string
	HashAlgorithm      string
	SignerSubject      string
	SignerSerialNumber string
}

var hashOIDs = map[string]asn1.ObjectIdentifier{
	"SHA-256": pkcs7.OIDDigestAlgorithmSHA256,
	"SHA-384": pkcs7.OIDDigestAlgorithmSHA384,
	"SHA-512": pkcs7.OIDDigestAlgorithmSHA512,
}

// Sign signs content using the A1 PKCS#12 container and returns a detached DER CMS SignedData.
//
// It signs with an expired certificate too, and does not check revocation (cmsSign.R6). Check the
// certificate first with icpcertificate.Inspect. It takes the certificate as PEM:
// `openssl pkcs12 -in a1.pfx -clcerts -nokeys -out cert.pem`
//
//	info, err := icpcertificate.Inspect(certPem, &icpcertificate.Options{
//		IntermediatesPem: chain,
//		Purpose:          "signing",
//	})
//	if err != nil {
//		return err
//	}
//	if !info.ChainValid {
//		return errors.New(info.FailureReason) // such as "expired"
//	}
//	signed, err := cmssign.Sign(cmssign.Input{Content: content, Pfx: pfx, Password: password})
func Sign(in Input) (*Signature, error) {
	if len(in.Content) == 0 {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "content", Rule: "cmsSign.R1", Message: "content must not be empty"}
	}
	if len(in.Pfx) == 0 {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R1", Message: "pfx must not be empty"}
	}
	if len(in.Pfx) > MaxPfxBytes {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R1", Message: "pfx exceeds maximum size"}
	}
	if len(in.Password) > MaxPasswordBytes {
		return nil, &Error{Kind: "invalid_argument", Function: "cmsSign.sign", Field: "password", Rule: "cmsSign.R1", Message: "password exceeds maximum size"}
	}
	if strings.ContainsRune(in.Password, 0) {
		return nil, &Error{Kind: "invalid_argument", Function: "cmsSign.sign", Field: "password", Rule: "cmsSign.R1", Message: "password must not have a NUL character"}
	}
	hashAlg := in.HashAlgorithm
	if hashAlg == "" {
		hashAlg = "SHA-256"
	}
	digestOID, ok := hashOIDs[hashAlg]
	if !ok {
		return nil, &Error{Kind: "invalid_argument", Function: "cmsSign.sign", Field: "hash_algorithm", Rule: "cmsSign.R4", Message: "unsupported hash algorithm"}
	}

	if err := checkLimits(in.Pfx); err != nil {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R2", Message: "PKCS#12 is malformed or asks for too many iterations"}
	}
	privKey, cert, caCerts, err := pkcs12.DecodeChain(in.Pfx, in.Password)
	if err != nil || privKey == nil || cert == nil {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R2", Message: "failed to open PKCS#12 container"}
	}

	rsaKey, ok := privKey.(*rsa.PrivateKey)
	if !ok || rsaKey.N.BitLen() < 2048 {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R3", Message: "signing key must be RSA >= 2048 bits"}
	}

	// DecodeChain gives the first certificate of the file, which can be a CA.
	certs := append([]*x509.Certificate{cert}, caCerts...)
	signer := slices.IndexFunc(certs, func(c *x509.Certificate) bool { return rsaKey.PublicKey.Equal(c.PublicKey) })
	if signer < 0 {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R2", Message: "PKCS#12 has no certificate for its private key"}
	}
	cert = certs[signer]

	sd, err := pkcs7.NewSignedData(in.Content)
	if err != nil {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R5", Message: "failed to initialize CMS SignedData"}
	}
	sd.SetDigestAlgorithm(digestOID)
	if err := sd.AddSigner(cert, rsaKey, pkcs7.SignerInfoConfig{}); err != nil {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R5", Message: "failed to sign CMS payload"}
	}
	for i, c := range certs {
		if i != signer {
			sd.AddCertificate(c)
		}
	}
	sd.Detach()
	der, err := sd.Finish()
	if err != nil {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R5", Message: "failed to encode CMS DER"}
	}

	serial := strings.TrimLeft(strings.ToLower(cert.SerialNumber.Text(16)), "0")
	if serial == "" {
		serial = "0"
	}

	subject, err := formatName(cert.RawSubject)
	if err != nil {
		return nil, &Error{Kind: "invalid_input", Function: "cmsSign.sign", Field: "pfx", Rule: "cmsSign.R5", Message: "certificate subject is malformed"}
	}

	return &Signature{
		Signature:          der,
		Format:             "cms_detached_der",
		HashAlgorithm:      hashAlg,
		SignerSubject:      subject,
		SignerSerialNumber: serial,
	}, nil
}
