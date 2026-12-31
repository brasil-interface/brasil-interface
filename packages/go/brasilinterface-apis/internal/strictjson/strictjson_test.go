package strictjson_test

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface-apis/internal/strictjson"
)

// TestLimits reads each body into a RawMessage, which keeps any JSON as it is (DEC-800, DEC-801).
func TestLimits(t *testing.T) {
	t.Parallel()
	for _, c := range []struct {
		body string
		ok   bool
	}{
		{strings.Repeat("[", 100) + strings.Repeat("]", 100), true},
		{strings.Repeat("[", 101) + strings.Repeat("]", 101), false},
		{strings.Repeat("{\"a\":", 101) + "1" + strings.Repeat("}", 101), false},
		{"[" + strings.Repeat("[],", 101) + "1]", true},
		{"[\"" + strings.Repeat("[", 101) + "\"]", true},
		{"[\"\\\"" + strings.Repeat("[", 101) + "\\\\\"]", true},
		{"[" + strings.Repeat("9", 10000) + "]", true},
		{"[" + strings.Repeat("9", 10001) + "]", false},
		{strings.Repeat("9", 10001), false},
		{"[\"" + strings.Repeat("9", 10001) + "\"]", true},
		{"[\"" + strings.Repeat("9", 10001) + "\"," + strings.Repeat("9", 10001) + "]", false},
		{"[" + strings.Repeat("9", 10001) + ",\"a\"]", false},
		{"[\"\\ud83d\\uDE00\"]", true},
		{"[\"\\\\ud800\"]", true},
		{"[\"\\uD7ff\"]", true},
		{"[\"\\ud800\"]", false},
		{"[\"\\uDC00\"]", false},
		{"[\"\\ude00\\ud83d\"]", false},
		{"[\"\\ud83dx\"]", false},
		{"[\"\\uD83D\\u0041\"]", false},
		{"[\"\\n\\ud83d\\ud83d\"]", false},
		{"\"abc", false},
		{"\"abc\\", false},
		{"", false},
	} {
		var raw json.RawMessage
		if err := strictjson.Unmarshal([]byte(c.body), &raw); (err == nil) != c.ok {
			t.Errorf("%.40q: error %v, want ok %v", c.body, err, c.ok)
		}
	}
}

type inner struct {
	ID int `json:"id"`
}

type embedded struct {
	Code *int `json:"code"`
}

type item struct {
	embedded

	Name  *string         `json:"nome"`
	Raw   json.RawMessage `json:"raw"`
	Inner inner           `json:"inner"`
	Plain int
}

// TestKeysMatchInTheirOwnCase checks that a key in another letter case is no key of the struct (DEC-801).
func TestKeysMatchInTheirOwnCase(t *testing.T) {
	t.Parallel()
	body := `[{"nome": "a", "NOME": "b", "\u004eome": "c", "raw": {"NOME": [1, "x"]}, "inner": {"ID": 1, "id": 2},` +
		` "Inner": null, "plain": 3, "code": 4, "CODE": 5, "other": {"nome": {}}}]`
	var got []item
	if err := strictjson.Unmarshal([]byte(body), &got); err != nil {
		t.Fatal(err)
	}
	v := got[0]
	if *v.Code != 4 || *v.Name != "a" || string(v.Raw) != `{"NOME": [1, "x"]}` || v.Inner.ID != 2 || v.Plain != 0 {
		t.Errorf("read %+v", v)
	}
	var byKey map[string]item
	if err := strictjson.Unmarshal([]byte(`{"A": {"Nome": "x"}, "a": {"nome": "y"}}`), &byKey); err != nil {
		t.Fatal(err)
	}
	if byKey["A"].Name != nil || *byKey["a"].Name != "y" {
		t.Errorf("read %+v", byKey)
	}
}

// TestTheBodyIsNotChanged checks that a blanked key is blanked in a copy.
func TestTheBodyIsNotChanged(t *testing.T) {
	t.Parallel()
	body := []byte(`{"NOME":"b"}`)
	want := append([]byte(nil), body...)
	var got item
	if err := strictjson.Unmarshal(body, &got); err != nil || got.Name != nil || !reflect.DeepEqual(body, want) {
		t.Errorf("read %+v, error %v, body %s", got, err, body)
	}
}
