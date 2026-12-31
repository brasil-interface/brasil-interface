package receivedinvoice

import (
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"crypto/x509"
	"encoding/pem"
	"errors"
	"slices"
	"strings"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/client"
)

const (
	ruleAddress     = "receivedInvoice.R1"
	ruleCertificate = "receivedInvoice.R2"

	certificateField = "certificatePem"
	keyField         = "privateKeyPem"
)

// errPEM never leaves the package: the errors here are replaced, because those of the platform may quote the text
// (receivedInvoice.R10).
var errPEM = errors.New("bad PEM")

// withoutMark is a PEM text without the U+FEFF that some editors write at its start: pem.Decode would skip the block.
func withoutMark(text string) string {
	return strings.TrimPrefix(text, "\ufeff")
}

// blocksOf reads all the blocks of a PEM text. pem.Decode skips one that it cannot read or that does not end, and a
// chain would go without it, so that is an error here.
func blocksOf(text string) ([]*pem.Block, error) {
	text = withoutMark(text)
	var found []*pem.Block
	for block, rest := pem.Decode([]byte(text)); block != nil; block, rest = pem.Decode(rest) {
		found = append(found, block)
	}
	if len(found) != strings.Count(text, "-----BEGIN ") {
		return nil, errPEM
	}
	return found, nil
}

// certificatesOf reads all the certificates of a PEM text, at least one.
func certificatesOf(text string) ([]*x509.Certificate, error) {
	blocks, err := blocksOf(text)
	if err != nil {
		return nil, err
	}
	var found []*x509.Certificate
	for _, block := range blocks {
		if block.Type != "CERTIFICATE" {
			continue
		}
		certificate, err := x509.ParseCertificate(block.Bytes)
		if err != nil {
			return nil, errPEM
		}
		found = append(found, certificate)
	}
	if len(found) == 0 {
		return nil, errPEM
	}
	return found, nil
}

// checkKey refuses a text whose key crypto/tls cannot read, as an encrypted one. It reads the same block and formats as
// tls.X509KeyPair, which gives one error for the key and the certificate.
func checkKey(text string) error {
	blocks, err := blocksOf(text)
	if err != nil {
		return err
	}
	at := slices.IndexFunc(blocks, func(b *pem.Block) bool { return strings.HasSuffix(b.Type, "PRIVATE KEY") })
	if at < 0 {
		return errPEM
	}
	block := blocks[at]
	_, pkcs8 := x509.ParsePKCS8PrivateKey(block.Bytes)
	_, pkcs1 := x509.ParsePKCS1PrivateKey(block.Bytes)
	_, sec1 := x509.ParseECPrivateKey(block.Bytes)
	if pkcs8 != nil && pkcs1 != nil && sec1 != nil {
		return errPEM
	}
	return nil
}

// tlsOf is the TLS that shows the certificate of the company. It checks the server against roots, or against those the
// platform trusts when roots is nil. The key stays in memory.
func tlsOf(function string, company *Company, roots *x509.CertPool) (*tls.Config, error) {
	pair, err := tls.X509KeyPair(company.CertificatePem.pem(), company.PrivateKeyPem.pem())
	if err != nil {
		return nil, client.Refuse(function, apis.KindInvalidArgument, keyField, ruleCertificate,
			"privateKeyPem is not the key of certificatePem")
	}
	if key, ok := pair.PrivateKey.(*rsa.PrivateKey); ok {
		// The platform refuses a weak key only when it signs, which is after the connection.
		if _, err := rsa.SignPKCS1v15(rand.Reader, key, crypto.SHA256, make([]byte, crypto.SHA256.Size())); err != nil {
			return nil, client.Refuse(function, apis.KindInvalidArgument, certificateField, ruleCertificate,
				"certificatePem has a key that the TLS refuses")
		}
	}
	return &tls.Config{
		MinVersion: tls.VersionTLS12,
		RootCAs:    roots,
		// A server may ask for the certificate only after it reads the address, with a second handshake (TLS 1.2).
		Renegotiation: tls.RenegotiateOnceAsClient,
		// Not Certificates: from those, crypto/tls sends none when the issuers the server names are not in the chain.
		GetClientCertificate: func(*tls.CertificateRequestInfo) (*tls.Certificate, error) { return &pair, nil },
	}, nil
}
