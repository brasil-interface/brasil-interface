package icpcertificate

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/asn1"
	"encoding/json"
	"encoding/pem"
	"errors"
	"math/big"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

func makeTestChain(t *testing.T, notBefore, notAfter time.Time, ku x509.KeyUsage, eku []x509.ExtKeyUsage, sanExt *pkix.Extension) (string, string) {
	t.Helper()
	caKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	caTmpl := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "TEST-ONLY ICP-Brasil Root"},
		NotBefore:             time.Date(2020, 1, 1, 0, 0, 0, 0, time.UTC),
		NotAfter:              time.Date(2035, 1, 1, 0, 0, 0, 0, time.UTC),
		KeyUsage:              x509.KeyUsageCertSign | x509.KeyUsageCRLSign,
		BasicConstraintsValid: true,
		IsCA:                  true,
	}
	caDER, err := x509.CreateCertificate(rand.Reader, caTmpl, caTmpl, &caKey.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	caCert, err := x509.ParseCertificate(caDER)
	if err != nil {
		t.Fatal(err)
	}

	leafKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	leafTmpl := &x509.Certificate{
		SerialNumber: big.NewInt(2),
		Subject:      pkix.Name{CommonName: "TEST-ONLY Holder"},
		NotBefore:    notBefore,
		NotAfter:     notAfter,
		KeyUsage:     ku,
		ExtKeyUsage:  eku,
	}
	if sanExt != nil {
		leafTmpl.ExtraExtensions = []pkix.Extension{*sanExt}
	}
	leafDER, err := x509.CreateCertificate(rand.Reader, leafTmpl, caCert, &leafKey.PublicKey, caKey)
	if err != nil {
		t.Fatal(err)
	}
	caPem := string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: caDER}))
	leafPem := string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: leafDER}))
	return caPem, leafPem
}

func makeIcpSan(t *testing.T, oid asn1.ObjectIdentifier, val string) *pkix.Extension {
	t.Helper()
	oct, err := asn1.Marshal(val)
	if err != nil {
		t.Fatal(err)
	}
	on := otherName{
		TypeID: oid,
		Value:  asn1.RawValue{Class: asn1.ClassContextSpecific, Tag: 0, IsCompound: true, Bytes: oct},
	}
	onBytes, err := asn1.MarshalWithParams(on, "tag:0")
	if err != nil {
		t.Fatal(err)
	}
	seqBytes, err := asn1.Marshal(asn1.RawValue{Class: asn1.ClassUniversal, Tag: asn1.TagSequence, IsCompound: true, Bytes: onBytes})
	if err != nil {
		t.Fatal(err)
	}
	return &pkix.Extension{Id: oidSAN, Value: seqBytes}
}

func TestInspectValidECpf(t *testing.T) {
	san := makeIcpSan(t, oidIcpCpf, "010119901234567890900000000000")
	caPem, leafPem := makeTestChain(
		t,
		time.Date(2025, 1, 1, 0, 0, 0, 0, time.UTC),
		time.Date(2028, 1, 1, 0, 0, 0, 0, time.UTC),
		x509.KeyUsageDigitalSignature,
		[]x509.ExtKeyUsage{x509.ExtKeyUsageClientAuth},
		san,
	)
	info, err := Inspect(leafPem, &Options{RootsPem: []string{caPem}, Now: "2026-06-01", Purpose: PurposeSigning})
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if info.Kind != "eCPF" || info.Cpf != "12345678909" {
		t.Fatalf("got kind=%s cpf=%s", info.Kind, info.Cpf)
	}
	if !info.ChainValid || info.Status != "chain_ok_revocation_unchecked" || info.Revocation != "not_checked" {
		t.Fatalf("unexpected status: %+v", info)
	}
}

func TestInspectBadCases(t *testing.T) {
	san := makeIcpSan(t, oidIcpCnpj, "12345678000195")
	caPem, leafPem := makeTestChain(
		t,
		time.Date(2025, 1, 1, 0, 0, 0, 0, time.UTC),
		time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC),
		x509.KeyUsageDigitalSignature,
		nil,
		san,
	)

	// Expired
	info, err := Inspect(leafPem, &Options{RootsPem: []string{caPem}, Now: "2026-06-01"})
	if err != nil || info.ChainValid || info.Status != "invalid" || info.FailureReason != "expired" {
		t.Fatalf("expected expired, got %+v err=%v", info, err)
	}

	// Unknown root (default ICP-Brasil roots do not trust our test CA)
	info, err = Inspect(leafPem, &Options{Now: "2025-06-01"})
	if err != nil || info.ChainValid || info.Status != "invalid" || info.FailureReason != "unknown_root" {
		t.Fatalf("expected unknown_root, got %+v err=%v", info, err)
	}

	// Wrong purpose (clientAuth requested, cert has no clientAuth EKU)
	info, err = Inspect(leafPem, &Options{RootsPem: []string{caPem}, Now: "2025-06-01", Purpose: PurposeClientAuth})
	if err != nil || info.ChainValid || info.Status != "invalid" || info.FailureReason != "wrong_purpose" {
		t.Fatalf("expected wrong_purpose, got %+v err=%v", info, err)
	}

	// Malformed PEM
	if _, err := Inspect("not-a-pem", nil); err == nil {
		t.Fatal("expected error for malformed PEM")
	}

	// Invalid purpose option
	if _, err := Inspect(leafPem, &Options{Purpose: "bogus"}); err == nil {
		t.Fatal("expected error for invalid purpose")
	}
}

func TestStringValueSkipsConstructed(t *testing.T) {
	const digits = "010119901234567890900000000000"
	if got := stringValue([]byte("\x04\x1e" + digits)); got != digits {
		t.Fatalf("got %q", got)
	}
	if got := stringValue([]byte("\x24\x1e" + digits)); got != "" {
		t.Fatalf("got %q", got)
	}
}

func TestInspectLimitsTheSizeOfAllIntermediates(t *testing.T) {
	atTheLimit := slices.Repeat([]string{strings.Repeat("x", maxPemChars)}, 8)
	_, err := Inspect("not-a-pem", &Options{IntermediatesPem: atTheLimit})
	var got *Error
	if !errors.As(err, &got) || got.Kind != ErrInvalidInput {
		t.Fatalf("at the limit: expected invalid_input, got %v", err)
	}
	_, err = Inspect("not-a-pem", &Options{IntermediatesPem: append(atTheLimit, "x")})
	if !errors.As(err, &got) || got.Kind != ErrInvalidArgument || got.Rule != "icpCertificate.R1" ||
		got.Field != "intermediatesPem" {
		t.Fatalf("over the limit: expected invalid_argument on intermediatesPem, got %+v", got)
	}
}

func TestMalformedCertificatesGiveInvalidInputOrAResult(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "domains", "icpCertificate", "malformed.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Now, Ca, Root                string
		Malformed, Refused, NoHolder map[string]string
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	inspect := func(id, pemText string) *Info {
		info, err := Inspect(pemText, &Options{IntermediatesPem: []string{doc.Ca}, RootsPem: []string{doc.Root}, Now: doc.Now})
		var got *Error
		if err != nil && (!errors.As(err, &got) || got.Kind != ErrInvalidInput) {
			t.Errorf("%s: expected invalid_input, got %v", id, err)
		}
		return info
	}
	for id, pemText := range doc.Malformed {
		inspect(id, pemText)
	}
	for id, pemText := range doc.Refused {
		if info := inspect(id, pemText); info != nil && info.ChainValid {
			t.Errorf("%s passes", id)
		}
	}
	for id, pemText := range doc.NoHolder {
		if info := inspect(id, pemText); info != nil && info.Cpf != "" {
			t.Errorf("%s gives a CPF", id)
		}
	}
}

func TestTheRootsOfThePackagePass(t *testing.T) {
	for _, root := range defaultRootsPem {
		info, err := Inspect(root, &Options{Now: "2026-06-01"})
		if err != nil || !info.ChainValid {
			t.Errorf("got %+v err=%v", info, err)
		}
	}
}

func TestHugeKeysEndFast(t *testing.T) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	huge := &rsa.PublicKey{N: new(big.Int).SetBit(big.NewInt(1), 371_999, 1), E: 65_537}
	issue := func(serial int64, isCA bool, public any) string {
		name := pkix.Name{CommonName: "TEST-ONLY CA with a huge key"}
		// The CAs differ in the serial number only, and each looks like the issuer of all.
		template := &x509.Certificate{
			SerialNumber: big.NewInt(serial), Subject: name, NotBefore: time.Date(2025, 1, 1, 0, 0, 0, 0, time.UTC),
			NotAfter: time.Date(2045, 1, 1, 0, 0, 0, 0, time.UTC), IsCA: isCA, BasicConstraintsValid: true,
			SignatureAlgorithm: x509.ECDSAWithSHA256,
		}
		if !isCA {
			template.Subject.CommonName = "TEST-ONLY Holder"
		}
		der, err := x509.CreateCertificate(rand.Reader, template, &x509.Certificate{Subject: name}, public, key)
		if err != nil {
			t.Fatal(err)
		}
		return string(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}))
	}
	var cas []string
	for serial := range int64(7) {
		cas = append(cas, issue(serial+2, true, huge))
	}
	start := time.Now()
	info, err := Inspect(issue(1, false, key.Public()), &Options{IntermediatesPem: cas, Now: "2026-06-01"})
	if err != nil || info.FailureReason != "unknown_root" || time.Since(start) > 2*time.Second {
		t.Fatalf("got %+v err=%v after %v", info, err, time.Since(start))
	}
}

func TestInspectRootOverThePemLimit(t *testing.T) {
	caPem, leafPem := makeTestChain(
		t,
		time.Date(2025, 1, 1, 0, 0, 0, 0, time.UTC),
		time.Date(2028, 1, 1, 0, 0, 0, 0, time.UTC),
		x509.KeyUsageDigitalSignature,
		nil,
		nil,
	)
	for _, root := range []string{"not-a-pem", caPem + strings.Repeat("x", maxPemChars+1-len(caPem))} {
		info, err := Inspect(leafPem, &Options{RootsPem: []string{caPem, root}, Now: "2026-06-01"})
		if err != nil || info.FailureReason != "invalid_chain" {
			t.Fatalf("expected invalid_chain, got %+v err=%v", info, err)
		}
	}
}

func TestInspectHostileChainsEndFast(t *testing.T) {
	for _, file := range []string{"hostile-chains.json", "hostile-chains-signed.json"} {
		raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "domains", "icpCertificate", file))
		if err != nil {
			t.Fatal(err)
		}
		var doc struct {
			Now  string `json:"now"`
			Root string `json:"root"`
			Sets []struct {
				ID            string   `json:"id"`
				Leaf          string   `json:"leaf"`
				Intermediates []string `json:"intermediates"`
			} `json:"sets"`
		}
		if err := json.Unmarshal(raw, &doc); err != nil {
			t.Fatal(err)
		}
		for _, set := range doc.Sets {
			for _, roots := range [][]string{nil, {doc.Root}} {
				start := time.Now()
				info, err := Inspect(set.Leaf, &Options{IntermediatesPem: set.Intermediates, RootsPem: roots, Now: doc.Now})
				if err != nil || info.ChainValid || info.FailureReason != "unknown_root" {
					t.Fatalf("%s: expected unknown_root, got %+v err=%v", set.ID, info, err)
				}
				if took := time.Since(start); took > 2*time.Second {
					t.Fatalf("%s: took %s", set.ID, took)
				}
			}
		}
	}
}

func TestDeepNestingGivesInvalidInputOrAResult(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "domains", "icpCertificate", "nested.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Now, Ca, Root, Leaf         string
		Certificates, Intermediates map[string]string
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	check := func(id, leaf string, cas ...string) {
		_, err := Inspect(leaf, &Options{IntermediatesPem: cas, RootsPem: []string{doc.Root}, Now: doc.Now})
		var got *Error
		if err != nil && (!errors.As(err, &got) || got.Kind != ErrInvalidInput) {
			t.Errorf("%s: got %v", id, err)
		}
	}
	for id, pemText := range doc.Certificates {
		check(id, pemText, doc.Ca)
	}
	for id, pemText := range doc.Intermediates {
		check(id, doc.Leaf, pemText, doc.Ca)
	}
}

func TestAnExtensionThatCannotBeReadDoesNotPassSigning(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "domains", "icpCertificate", "signing.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Now, Ca, Root string
		Refused       map[string]string
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for id, pemText := range doc.Refused {
		info, err := Inspect(pemText, &Options{
			IntermediatesPem: []string{doc.Ca}, RootsPem: []string{doc.Root}, Now: doc.Now, Purpose: PurposeSigning,
		})
		var got *Error
		if err != nil && (!errors.As(err, &got) || got.Kind != ErrInvalidInput) {
			t.Errorf("%s: got %v", id, err)
		}
		if err == nil && info.ChainValid {
			t.Errorf("%s: passed", id)
		}
	}
}

func TestAChainWithLimitsIsRefusedAlsoWhenItObeysThem(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "domains", "icpCertificate", "limited.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Now    string
		Chains map[string]struct{ Root, Ca, Leaf string }
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for id, chain := range doc.Chains {
		info, err := Inspect(chain.Leaf, &Options{
			IntermediatesPem: []string{chain.Ca}, RootsPem: []string{chain.Root}, Now: doc.Now,
		})
		if err != nil || info.ChainValid {
			t.Errorf("%s: got %+v, %v", id, info, err)
		}
	}
}
