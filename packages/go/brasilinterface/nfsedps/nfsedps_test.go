package nfsedps_test

import (
	"errors"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/nfsedps"
)

const (
	cnpjID      = "DPS355030824730000500010100001000000000000001"
	cnpjAlnumID = "DPS3550308212ABC34501DE3500001000000000000001"
	cpfID       = "DPS355030810001234567890900001000000000000001"
)

func wantError(t *testing.T, err error, kind brasilinterface.Kind, fn, rule string) {
	t.Helper()
	var e *brasilinterface.Error
	if !errors.As(err, &e) {
		t.Fatalf("err = %v, want a library error", err)
	}
	if e.Kind != kind || e.Function != fn || e.Rule != rule {
		t.Fatalf("error = {%s %s %s}, want {%s %s %s}", e.Kind, e.Function, e.Rule, kind, fn, rule)
	}
}

func TestIsValidId(t *testing.T) {
	t.Parallel()
	for _, v := range []string{
		cnpjID,
		cnpjAlnumID,
		strings.ToLower(cnpjAlnumID),
		cpfID,
		"DPS 3550308 247300005000101 00001 000000000000001",
	} {
		if !nfsedps.IsValidId(v) {
			t.Errorf("IsValidId(%q) = false, want true", v)
		}
	}
	for _, v := range []string{
		"DPS355030811111234567890900001000000000000001",
		"DPS35503081000A234567890900001000000000000001",
		"DPS355030834730000500010100001000000000000001",
		"NFS355030824730000500010100001000000000000001",
		"DPS355030A24730000500010100001000000000000001",
		"DPS35503082473000050001010000A000000000000001",
		cnpjID[:44],
		"",
		strings.Repeat(" ", 220) + cnpjID,
	} {
		if nfsedps.IsValidId(v) {
			t.Errorf("IsValidId(%q) = true, want false", v)
		}
	}
}

func TestParseId(t *testing.T) {
	t.Parallel()
	got, err := nfsedps.ParseId(cnpjID)
	want := nfsedps.IdInfo{
		MunicipalityCode: "3550308",
		InscType:         "2",
		Insc:             "47300005000101",
		Series:           "00001",
		Number:           "000000000000001",
	}
	if err != nil || got != want {
		t.Errorf("ParseId(cnpjID) = %+v, %v; want %+v", got, err, want)
	}
	got, err = nfsedps.ParseId(cpfID)
	want = nfsedps.IdInfo{
		MunicipalityCode: "3550308",
		InscType:         "1",
		Insc:             "12345678909",
		Series:           "00001",
		Number:           "000000000000001",
	}
	if err != nil || got != want {
		t.Errorf("ParseId(cpfID) = %+v, %v; want %+v", got, err, want)
	}
	got, err = nfsedps.ParseId(strings.ToLower(cnpjAlnumID))
	if err != nil || got.Insc != "12ABC34501DE35" {
		t.Errorf("ParseId(lower) = %+v, %v; want insc 12ABC34501DE35", got, err)
	}
	_, err = nfsedps.ParseId("bad")
	wantError(t, err, brasilinterface.KindInvalidInput, "nfseDps.parseId", "nfseDps.R1")
}

func TestBuildId(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		in   nfsedps.IdInput
		want string
	}{
		{nfsedps.IdInput{"3550308", "2", "47300005000101", "1", "1"}, cnpjID},
		{nfsedps.IdInput{" 3550308 ", " 2 ", " 12abc34501de35 ", " 1 ", " 1 "}, cnpjAlnumID},
		{nfsedps.IdInput{"3550308", "1", "12345678909", "1", "1"}, cpfID},
	} {
		got, err := nfsedps.BuildId(&tc.in)
		if err != nil || got != tc.want {
			t.Errorf("BuildId(%+v) = %q, %v; want %q", tc.in, got, err, tc.want)
		}
	}
	for _, tc := range []nfsedps.IdInput{
		{"355030", "2", "47300005000101", "1", "1"},
		{"\ufeff3550308", "2", "47300005000101", "1", "1"},
		{"3550308", "3", "47300005000101", "1", "1"},
		{"3550308", "1", "1234567890", "1", "1"},
		{"3550308", "1", "1234567890A", "1", "1"},
		{"3550308", "2", "4730000500010", "1", "1"},
		{"3550308", "2", "4730000500010-", "1", "1"},
		{"3550308", "2", "47300005000101", "", "1"},
		{"3550308", "2", "47300005000101", "123456", "1"},
		{"3550308", "2", "47300005000101", "1", ""},
		{"3550308", "2", "47300005000101", "1", "1234567890123456"},
	} {
		_, err := nfsedps.BuildId(&tc)
		wantError(t, err, brasilinterface.KindInvalidInput, "nfseDps.buildId", "nfseDps.R3")
	}
	_, err := nfsedps.BuildId(nil)
	wantError(t, err, brasilinterface.KindInvalidInput, "nfseDps.buildId", "nfseDps.R3")
}
