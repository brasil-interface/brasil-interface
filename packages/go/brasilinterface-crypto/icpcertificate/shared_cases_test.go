package icpcertificate

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"testing"
)

type sharedCaseFile struct {
	Cases []struct {
		ID      string   `json:"id"`
		Args    []string `json:"args"`
		Options struct {
			IntermediatesPem []string `json:"intermediatesPem"`
			RootsPem         []string `json:"rootsPem"`
			Now              string   `json:"now"`
			Purpose          string   `json:"purpose"`
		} `json:"options"`
		Expect struct {
			Returns *struct {
				Kind          string   `json:"kind"`
				Cpf           *string  `json:"cpf"`
				Cnpj          *string  `json:"cnpj"`
				ChainValid    bool     `json:"chainValid"`
				Revocation    string   `json:"revocation"`
				Status        string   `json:"status"`
				Purposes      []string `json:"purposes"`
				FailureReason reasons  `json:"failureReason"`
			} `json:"returns"`
			Error *struct {
				Kind string `json:"kind"`
				Rule string `json:"rule"`
			} `json:"error"`
		} `json:"expect"`
	} `json:"cases"`
}

// reasons holds one failure reason (null is ""), or the list of the ones the rule allows (icpCertificate.R3).
type reasons []string

func (r *reasons) UnmarshalJSON(raw []byte) error {
	if json.Unmarshal(raw, (*[]string)(r)) == nil && *r != nil {
		return nil
	}
	*r = reasons{""}
	return json.Unmarshal(raw, &(*r)[0])
}

func TestSharedCases(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "..", "spec", "cases", "icpCertificate.json"))
	if err != nil {
		t.Fatal(err)
	}
	var doc sharedCaseFile
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatal(err)
	}
	for _, tc := range doc.Cases {
		t.Run(tc.ID, func(t *testing.T) {
			info, err := Inspect(tc.Args[0], &Options{
				IntermediatesPem: tc.Options.IntermediatesPem,
				RootsPem:         tc.Options.RootsPem,
				Now:              tc.Options.Now,
				Purpose:          Purpose(tc.Options.Purpose),
			})
			if tc.Expect.Error != nil {
				var ce *Error
				if !errors.As(err, &ce) || string(ce.Kind) != tc.Expect.Error.Kind {
					t.Fatalf("expected error %s, got %v", tc.Expect.Error.Kind, err)
				}
				return
			}
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			want := tc.Expect.Returns
			wantCpf := ""
			if want.Cpf != nil {
				wantCpf = *want.Cpf
			}
			wantCnpj := ""
			if want.Cnpj != nil {
				wantCnpj = *want.Cnpj
			}
			if info.Kind != want.Kind || info.Cpf != wantCpf || info.Cnpj != wantCnpj ||
				info.ChainValid != want.ChainValid || info.Status != want.Status ||
				info.Revocation != want.Revocation || !slices.Contains(want.FailureReason, info.FailureReason) {
				t.Fatalf("got %+v, want %+v", info, want)
			}
			if want.Purposes != nil && !slices.Equal(want.Purposes, info.Purposes) {
				t.Fatalf("got purposes %v, want %v", info.Purposes, want.Purposes)
			}
		})
	}
}
