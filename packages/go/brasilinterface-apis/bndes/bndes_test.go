package bndes_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	apis "github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/bndes"
)

func fakeServer(t *testing.T, status *int, body *string) apis.Option {
	t.Helper()
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(*status)
		_, _ = w.Write([]byte(*body))
	}))
	t.Cleanup(s.Close)
	return apis.WithBaseUrl(s.URL)
}

func TestSearchDatasets(t *testing.T) {
	t.Parallel()
	status := http.StatusOK
	body := `{"success":true,"result":{"count":21,"results":[` +
		`{"id":"1","name":"n","title":"t","notes":null,"url":"",` +
		`"organization":null,"metadata_modified":null,"num_resources":0}]}}`
	opt := fakeServer(t, &status, &body)
	ctx := context.Background()

	page, err := bndes.SearchDatasets(ctx, bndes.DatasetSearchQuery{Query: "a b"}, opt)
	if err != nil || !page.HasMore || len(page.Items) != 1 || page.Items[0].Link != nil {
		t.Fatalf("unexpected page: %+v err=%v", page, err)
	}

	status = http.StatusNotFound
	body = `{}`
	if _, err := bndes.SearchDatasets(ctx, bndes.DatasetSearchQuery{Query: "a"}, opt); err == nil {
		t.Fatal("expected not_found error")
	}
}

func TestGetDataset(t *testing.T) {
	t.Parallel()
	status := http.StatusNotFound
	body := `{}`
	opt := fakeServer(t, &status, &body)
	ctx := context.Background()

	if ds, err := bndes.GetDataset(ctx, "missing", opt); err != nil || ds != nil {
		t.Fatalf("expected nil,nil got %+v err=%v", ds, err)
	}

	status = http.StatusInternalServerError
	if _, err := bndes.GetDataset(ctx, "boom", opt); err == nil {
		t.Fatal("expected upstream error on 500")
	}

	status = http.StatusOK
	body = `{"success":true,"result":{"id":"1","name":"n","title":"t","notes":"d",` +
		`"url":"https://x","organization":{"title":"BNDES"},"license_title":"ODbL",` +
		`"metadata_modified":"2026-01-01","tags":[{"name":"tag"}],` +
		`"resources":[{"id":"r1","name":"CSV","format":"CSV","url":"",` +
		`"description":null,"size":512,"last_modified":null}]}}`
	ds, err := bndes.GetDataset(ctx, "n", opt)
	if err != nil || ds == nil || ds.Resources[0].Size == nil || *ds.Resources[0].Size != 512 {
		t.Fatalf("unexpected dataset: %+v err=%v", ds, err)
	}
}

func TestBadShapes(t *testing.T) {
	t.Parallel()
	status := http.StatusOK
	body := ""
	opt := fakeServer(t, &status, &body)
	ctx := context.Background()

	badSearch := []string{
		"not json",
		`{"success":false,"result":{}}`,
		`{"success":true,"result":{"count":"bad","results":[]}}`,
		`{"success":true,"result":{"count":1,"results":[{}]}}`,
		`{"success":true,"result":{"count":1,"results":"nope"}}`,
		`{"success":true,"result":{"count":1,"results":[` +
			`{"id":"1","name":"n","title":"t","notes":null,"url":"",` +
			`"organization":"bad","metadata_modified":null,"num_resources":0}]}}`,
	}
	for _, b := range badSearch {
		body = b
		if _, err := bndes.SearchDatasets(ctx, bndes.DatasetSearchQuery{Query: "a"}, opt); err == nil {
			t.Fatalf("expected upstream error for %s", b)
		}
	}

	badDS := []string{
		"not json",
		`{"success":false,"result":{}}`,
		`{"success":true,"result":{"id":"1","name":"n","title":"t","notes":null,"url":"",` +
			`"organization":null,"license_title":null,"metadata_modified":null,` +
			`"tags":"bad","resources":[]}}`,
		`{"success":true,"result":{"id":"1","name":"n","title":"t","notes":null,"url":"",` +
			`"organization":null,"license_title":null,"metadata_modified":null,` +
			`"tags":[],"resources":[{"id":1}]}}`,
	}
	for _, b := range badDS {
		body = b
		if _, err := bndes.GetDataset(ctx, "n", opt); err == nil {
			t.Fatalf("expected upstream error for %s", b)
		}
	}
}

func TestValidation(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	zero := int64(0)
	badQueries := []bndes.DatasetSearchQuery{
		{Query: "a\xff"},
		{Query: strings.Repeat("x", 257)},
		{Query: "   "},
		{Query: "a", Page: &zero},
	}
	for _, q := range badQueries {
		if _, err := bndes.SearchDatasets(ctx, q); err == nil {
			t.Fatalf("expected error for %+v", q)
		}
	}
	if _, err := bndes.SearchDatasets(ctx, bndes.DatasetSearchQuery{Query: "a"}, apis.WithTimeout(0)); err == nil {
		t.Fatal("expected bad option error")
	}
	if _, err := bndes.GetDataset(ctx, "a\xff"); err == nil {
		t.Fatal("expected invalid utf-8 error")
	}
	if _, err := bndes.GetDataset(ctx, "a", apis.WithTimeout(0)); err == nil {
		t.Fatal("expected bad option error")
	}
}
