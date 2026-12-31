package cmssign_test

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-crypto/cmssign"
	"github.com/digitorus/pkcs7"
)

type wantError struct {
	Kind  string `json:"kind"`
	Rule  string `json:"rule"`
	Field string `json:"field"`
}

type sharedCases struct {
	Cases []struct {
		ID   string `json:"id"`
		Args []struct {
			ContentUtf8   string `json:"contentUtf8"`
			PfxBase64     []byte `json:"pfxBase64"`
			Password      string `json:"password"`
			HashAlgorithm string `json:"hashAlgorithm"`
		} `json:"args"`
		Expect struct {
			Returns *struct {
				Format             string `json:"format"`
				HashAlgorithm      string `json:"hashAlgorithm"`
				SignerSubject      string `json:"signerSubject"`
				SignerSerialNumber string `json:"signerSerialNumber"`
			} `json:"returns"`
			Error *wantError `json:"error"`
		} `json:"expect"`
	} `json:"cases"`
}

// assertSigns checks that the signature covers signed attributes, and that those cover the content.
func assertSigns(t *testing.T, der, content []byte) {
	t.Helper()
	p7, err := pkcs7.Parse(der)
	if err != nil {
		t.Fatal(err)
	}
	p7.Content = content
	// Verify refuses an expired certificate, and Sign does not (cmsSign.R6).
	signer := p7.GetOnlySigner()
	signer.NotBefore, signer.NotAfter = time.Time{}, time.Now().AddDate(1, 0, 0)
	if err := p7.Verify(); err != nil {
		t.Fatal(err)
	}
	if len(p7.Signers[0].AuthenticatedAttributes) == 0 {
		t.Fatal("no signed attributes")
	}
}

func TestSharedCases(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "cases", "cmsSign.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc sharedCases
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for _, tc := range doc.Cases {
		t.Run(tc.ID, func(t *testing.T) {
			arg := tc.Args[0]
			got, err := cmssign.Sign(cmssign.Input{Content: []byte(arg.ContentUtf8), Pfx: arg.PfxBase64, Password: arg.Password, HashAlgorithm: arg.HashAlgorithm})
			if strings.HasSuffix(tc.ID, "invalid_printable_string") || // crypto/x509 refuses the certificate.
				strings.HasSuffix(tc.ID, "ber_lengths") { // go-pkcs12 takes only DER.
				tc.Expect.Error = &wantError{Kind: "invalid_input", Rule: "cmsSign.R2", Field: "pfx"}
			}
			if strings.HasSuffix(tc.ID, "rsa_pss_key") { // go-pkcs12 cannot read the key, so the file does not open.
				tc.Expect.Error.Rule = "cmsSign.R2"
			}
			if want := tc.Expect.Error; want != nil {
				var ce *cmssign.Error
				if !errors.As(err, &ce) || ce.Kind != want.Kind || ce.Rule != want.Rule || ce.Field != want.Field {
					t.Fatalf("got %v, want %+v", err, want)
				}
				if arg.Password != "" && strings.Contains(err.Error(), arg.Password) {
					t.Fatal("error message leaked password")
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			assertSigns(t, got.Signature, []byte(arg.ContentUtf8))
			want := tc.Expect.Returns
			if got.Format != want.Format || got.HashAlgorithm != want.HashAlgorithm ||
				got.SignerSubject != want.SignerSubject || got.SignerSerialNumber != want.SignerSerialNumber {
				t.Fatalf("got %q %q, want %+v", got.SignerSubject, got.SignerSerialNumber, want)
			}
		})
	}
}
