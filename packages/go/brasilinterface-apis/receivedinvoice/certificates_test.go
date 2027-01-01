package receivedinvoice_test

import (
	"bytes"
	"crypto"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
	"encoding/pem"
	"math/big"
	"net"
	"regexp"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

// Every certificate, key and company here is invented, and made at each run.

const (
	companyName = "EMPRESA INVENTADA:12ABC34501DE35"
	localhost   = "127.0.0.1"
)

// issued is a certificate with its key.
type issued struct {
	certificate *x509.Certificate
	key         crypto.Signer
}

func must[T any](v T, err error) T {
	if err != nil {
		panic(err)
	}
	return v
}

func newRSAKey(bits int) *rsa.PrivateKey {
	return must(rsa.GenerateKey(rand.Reader, bits))
}

func newECKey() crypto.Signer {
	return must(ecdsa.GenerateKey(elliptic.P256(), rand.Reader))
}

// issue makes a certificate, signed by itself with no issuer. With a host it is of a server.
func issue(name string, key crypto.Signer, issuer *issued, host string) *issued {
	template := &x509.Certificate{
		SerialNumber:          must(rand.Int(rand.Reader, big.NewInt(1<<62))),
		Subject:               pkix.Name{CommonName: name},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(time.Hour),
		BasicConstraintsValid: true,
		IsCA:                  strings.HasSuffix(name, "CA"),
	}
	if host != "" {
		template.IPAddresses = []net.IP{net.ParseIP(host)}
	}
	parent, signer := template, key
	if issuer != nil {
		parent, signer = issuer.certificate, issuer.key
	}
	der := must(x509.CreateCertificate(rand.Reader, template, parent, key.Public(), signer))
	return &issued{must(x509.ParseCertificate(der)), key}
}

func pemOf(kind string, der []byte) string {
	return string(pem.EncodeToMemory(&pem.Block{Type: kind, Bytes: der}))
}

func (i *issued) pem() string {
	return pemOf("CERTIFICATE", i.certificate.Raw)
}

func (i *issued) keyPem() string {
	return pemOf("PRIVATE KEY", must(x509.MarshalPKCS8PrivateKey(i.key)))
}

func (i *issued) pair() tls.Certificate {
	return tls.Certificate{Certificate: [][]byte{i.certificate.Raw}, PrivateKey: i.key}
}

func (i *issued) pool() *x509.CertPool {
	pool := x509.NewCertPool()
	pool.AddCert(i.certificate)
	return pool
}

// encryptedPem is a key in PKCS 8 with a password: PBES2 with PBKDF2 and AES-256-CBC (RFC 8018).
func encryptedPem(key crypto.Signer) string {
	type algorithm struct {
		ID         asn1.ObjectIdentifier
		Parameters any
	}
	type derivation struct {
		Salt       []byte
		Iterations int
		PRF        algorithm
	}
	type scheme struct{ Derivation, Cipher algorithm }
	type encrypted struct {
		Algorithm algorithm
		Data      []byte
	}
	random := make([]byte, 32)
	_ = must(rand.Read(random))
	salt, iv := random[:16], random[16:]
	block := must(aes.NewCipher(must(pbkdf2.Key(sha256.New, "invented", salt, 2048, 32))))
	data := must(x509.MarshalPKCS8PrivateKey(key))
	fill := aes.BlockSize - len(data)%aes.BlockSize
	data = append(data, strings.Repeat(string(rune(fill)), fill)...)
	cipher.NewCBCEncrypter(block, iv).CryptBlocks(data, data)
	return pemOf("ENCRYPTED PRIVATE KEY", must(asn1.Marshal(encrypted{
		algorithm{asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 5, 13}, scheme{
			algorithm{asn1.ObjectIdentifier{1, 2, 840, 113549, 1, 5, 12}, derivation{
				salt, 2048, algorithm{asn1.ObjectIdentifier{1, 2, 840, 113549, 2, 9}, asn1.NullRawValue},
			}},
			algorithm{asn1.ObjectIdentifier{2, 16, 840, 1, 101, 3, 4, 1, 42}, iv},
		}},
		data,
	})))
}

// authority is the invented certificates of a run.
type authority struct {
	root, middle, company, stranger, serverRoot, server *issued
	pems                                                map[string]string
}

var invented = sync.OnceValue(func() *authority {
	a := &authority{}
	a.root = issue("Invented Company Root CA", newECKey(), nil, "")
	a.middle = issue("Invented Company CA", newECKey(), a.root, "")
	a.company = issue(companyName, newECKey(), a.middle, "")
	a.stranger = issue("OUTRA EMPRESA INVENTADA", newECKey(), a.middle, "")
	a.serverRoot = issue("Invented Server CA", newECKey(), nil, "")
	a.server = issue(localhost, newECKey(), a.serverRoot, localhost)
	rsaKey := &issued{key: newRSAKey(2048)}
	weak := issue(companyName, newRSAKey(1024), a.middle, "")
	firstBytes := regexp.MustCompile(`(BEGIN CERTIFICATE-{5}\n).{20}`)
	a.pems = map[string]string{
		"root": a.root.pem(), "middle": a.middle.pem(), "company": a.company.pem(), "serverRoot": a.serverRoot.pem(),
		"brokenMiddle": firstBytes.ReplaceAllString(a.middle.pem(), "${1}AAAA"),
		"companyKey":   a.company.keyPem(), "strangerKey": a.stranger.keyPem(),
		"companyKeyEncrypted": encryptedPem(a.company.key), "rsaKey": rsaKey.keyPem(),
		"weak": weak.pem(), "weakKey": weak.keyPem(), "damaged": damaged(a.company, 4),
		"badVersion": badVersion(a.company),
		"damagedKey": damagedKey(a.company), "badCurveKey": badCurveKey(a.company),
	}
	for name, text := range shared().PemTexts {
		a.pems[name] = text
	}
	return a
})

// damaged is a certificate with another byte at i.
func damaged(from *issued, i int) string {
	der := slices.Clone(from.certificate.Raw)
	der[i] ^= 1
	return pemOf("CERTIFICATE", der)
}

func badVersion(from *issued) string {
	der := bytes.Replace(from.certificate.Raw, []byte{0xa0, 3, 2, 1, 2}, []byte{0xa0, 3, 2, 1, 9}, 1)
	return pemOf("CERTIFICATE", der)
}

// damagedKey is the PKCS 8 key with another private value, and its public one as it was.
func damagedKey(from *issued) string {
	der := must(x509.MarshalPKCS8PrivateKey(from.key))
	der[bytes.Index(der, []byte{4, 32})+2+31] ^= 1
	return pemOf("PRIVATE KEY", der)
}

func badCurveKey(from *issued) string {
	curve := []byte{0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7}
	unknown := append(slices.Clone(curve[:7]), 9)
	return pemOf("PRIVATE KEY", bytes.Replace(must(x509.MarshalPKCS8PrivateKey(from.key)), curve, unknown, 1))
}

// secrets are the texts no error shows: those of the cases, and a line of each key and certificate.
func secrets() []string {
	hidden := append([]string{}, shared().Secrets...)
	for _, name := range []string{"companyKey", "strangerKey", "company"} {
		hidden = append(hidden, strings.Split(invented().pems[name], "\n")[1])
	}
	return hidden
}

func wantNoSecret(t *testing.T, shown string) {
	t.Helper()
	for _, secret := range secrets() {
		if strings.Contains(shown, secret) {
			t.Errorf("%s shows %s", shown, secret)
		}
	}
}
