package cmssign_test

import (
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-crypto/cmssign"
)

func makeTestPfx(t *testing.T, bits string, password string, others ...string) ([]byte, []byte) {
	t.Helper()
	dir := t.TempDir()
	key := filepath.Join(dir, "k.pem")
	crt := filepath.Join(dir, "c.pem")
	pfx := filepath.Join(dir, "a1.p12")

	cmd1 := exec.Command("openssl", "req", "-x509", "-newkey", "rsa:"+bits, "-nodes",
		"-keyout", key, "-out", crt, "-subj", "/CN=TEST-ONLY A1 Signer", "-days", "365",
		"-set_serial", "0x1234", "-addext", "keyUsage=critical,digitalSignature,nonRepudiation")
	if out, err := cmd1.CombinedOutput(); err != nil {
		t.Fatalf("openssl req failed: %v: %s", err, out)
	}
	made, err := os.ReadFile(crt)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(crt, append(made, strings.Join(others, "")...), 0o600); err != nil {
		t.Fatal(err)
	}
	cmd2 := exec.Command("openssl", "pkcs12", "-export", "-inkey", key, "-in", crt,
		"-out", pfx, "-passout", "pass:"+password)
	if out, err := cmd2.CombinedOutput(); err != nil {
		t.Fatalf("openssl pkcs12 failed: %v: %s", err, out)
	}
	pfxBytes, err := os.ReadFile(pfx)
	if err != nil {
		t.Fatal(err)
	}
	crtBytes, err := os.ReadFile(crt)
	if err != nil {
		t.Fatal(err)
	}
	return pfxBytes, crtBytes
}

func TestSignAndVerifyWithOpenssl(t *testing.T) {
	pfx, crt := makeTestPfx(t, "2048", "test-only-pass")
	content := []byte("TEST-ONLY document payload for detached CMS signing")
	sig, err := cmssign.Sign(cmssign.Input{Content: content, Pfx: pfx, Password: "test-only-pass"})
	if err != nil {
		t.Fatalf("Sign failed: %v", err)
	}
	if sig.Format != "cms_detached_der" || sig.HashAlgorithm != "SHA-256" || sig.SignerSubject != "CN=TEST-ONLY A1 Signer" || sig.SignerSerialNumber != "1234" {
		t.Fatalf("unexpected signature metadata: %+v", sig)
	}

	dir := t.TempDir()
	doc := filepath.Join(dir, "doc.bin")
	p7s := filepath.Join(dir, "sig.p7s")
	ca := filepath.Join(dir, "ca.pem")
	out := filepath.Join(dir, "out.bin")
	_ = os.WriteFile(doc, content, 0o600)
	_ = os.WriteFile(p7s, sig.Signature, 0o600)
	_ = os.WriteFile(ca, crt, 0o600)

	ver := exec.Command("openssl", "cms", "-verify", "-binary", "-inform", "DER",
		"-in", p7s, "-content", doc, "-CAfile", ca, "-no_check_time", "-out", out)
	if outBytes, err := ver.CombinedOutput(); err != nil {
		t.Fatalf("openssl cms -verify failed: %v: %s", err, outBytes)
	}

	_ = os.WriteFile(doc, []byte("TAMPERED"), 0o600)
	bad := exec.Command("openssl", "cms", "-verify", "-binary", "-inform", "DER",
		"-in", p7s, "-content", doc, "-CAfile", ca, "-no_check_time", "-out", out)
	if err := bad.Run(); err == nil {
		t.Fatal("expected tampered content verification to fail")
	}
}

func TestRejectsBadInputsWithoutLeakingPassword(t *testing.T) {
	pfx, _ := makeTestPfx(t, "2048", "test-only-pass")
	secret := "super-secret-wrong-pass-999"
	_, err := cmssign.Sign(cmssign.Input{Content: []byte("abc"), Pfx: pfx, Password: secret})
	var ce *cmssign.Error
	if !errors.As(err, &ce) || ce.Kind != "invalid_input" || ce.Rule != "cmsSign.R2" {
		t.Fatalf("unexpected error: %v", err)
	}
	if strings.Contains(ce.Message, secret) {
		t.Fatal("error message leaked password")
	}

	_, err = cmssign.Sign(cmssign.Input{Content: []byte("abc"), Pfx: pfx, Password: "test-only-pass", HashAlgorithm: "SHA-1"})
	if !errors.As(err, &ce) || ce.Kind != "invalid_argument" || ce.Rule != "cmsSign.R4" {
		t.Fatalf("unexpected hash error: %v", err)
	}

	weak, _ := makeTestPfx(t, "1024", "test-only-pass")
	_, err = cmssign.Sign(cmssign.Input{Content: []byte("abc"), Pfx: weak, Password: "test-only-pass"})
	if !errors.As(err, &ce) || ce.Kind != "invalid_input" || ce.Rule != "cmsSign.R3" {
		t.Fatalf("unexpected weak key error: %v", err)
	}
}

func TestInputRedactsSecrets(t *testing.T) {
	in := cmssign.Input{
		Content:       []byte("payload"),
		Pfx:           []byte("SECRET_PFX_BYTES"),
		Password:      "SECRET_PASSWORD_123",
		HashAlgorithm: "SHA-256",
	}
	for _, formatted := range []string{
		in.String(),
		in.GoString(),
	} {
		if strings.Contains(formatted, "SECRET_PASSWORD_123") || strings.Contains(formatted, "SECRET_PFX_BYTES") {
			t.Fatalf("Input leaked secret: %s", formatted)
		}
	}
}

// A certificate next to the one of the signer. The key is made here, so that none is saved.
func TestRefusesAFileWithARelativeCrlName(t *testing.T) {
	raw, err := os.ReadFile("../../../../spec/cases/icpCertificate.json")
	if err != nil {
		t.Fatal(err)
	}
	var doc struct {
		Cases []struct {
			ID   string   `json:"id"`
			Args []string `json:"args"`
		} `json:"cases"`
	}
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	sign := func(name string) error {
		for _, c := range doc.Cases {
			if c.ID == "icpCertificate.inspect."+name {
				pfx, _ := makeTestPfx(t, "2048", "test-only-pass", c.Args[0])
				_, err := cmssign.Sign(cmssign.Input{Content: []byte("abc"), Pfx: pfx, Password: "test-only-pass"})
				return err
			}
		}
		t.Fatalf("no case %s", name)
		return nil
	}
	if err := sign("crl_full_urls"); err != nil {
		t.Fatalf("a full URL was refused: %v", err)
	}
	var ce *cmssign.Error
	if err := sign("crl_relative_name"); !errors.As(err, &ce) || ce.Kind != "invalid_input" || ce.Rule != "cmsSign.R2" {
		t.Fatalf("unexpected error: %v", err)
	}
}
