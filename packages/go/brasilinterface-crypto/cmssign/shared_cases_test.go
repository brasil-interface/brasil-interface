package cmssign_test

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-crypto/cmssign"
)

type sharedCases struct {
	Cases []struct {
		ID   string `json:"id"`
		Args []struct {
			ContentUtf8 string `json:"contentUtf8"`
			PfxBase64   []byte `json:"pfxBase64"`
			Password    string `json:"password"`
		} `json:"args"`
		Expect struct {
			Returns *struct {
				Format             string `json:"format"`
				HashAlgorithm      string `json:"hashAlgorithm"`
				SignerSubject      string `json:"signerSubject"`
				SignerSerialNumber string `json:"signerSerialNumber"`
			} `json:"returns"`
			Error *struct {
				Kind  string `json:"kind"`
				Rule  string `json:"rule"`
				Field string `json:"field"`
			} `json:"error"`
		} `json:"expect"`
	} `json:"cases"`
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
			got, err := cmssign.Sign(cmssign.Input{Content: []byte(arg.ContentUtf8), Pfx: arg.PfxBase64, Password: arg.Password})
			if want := tc.Expect.Error; want != nil {
				var ce *cmssign.Error
				if !errors.As(err, &ce) || ce.Kind != want.Kind || ce.Rule != want.Rule || ce.Field != want.Field {
					t.Fatalf("got %v, want %+v", err, want)
				}
				if strings.Contains(err.Error(), arg.Password) {
					t.Fatal("error message leaked password")
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			want := tc.Expect.Returns
			if got.Format != want.Format || got.HashAlgorithm != want.HashAlgorithm ||
				got.SignerSubject != want.SignerSubject || got.SignerSerialNumber != want.SignerSerialNumber {
				t.Fatalf("got %q %q, want %+v", got.SignerSubject, got.SignerSerialNumber, want)
			}
		})
	}
}
