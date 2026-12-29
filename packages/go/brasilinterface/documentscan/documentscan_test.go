package documentscan_test

import (
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/documentscan"
)

const (
	cpf       = "17286809725"
	cnpj      = "12.abc.345/01de-35"
	cnpjValue = "12ABC34501DE35"
	cpfType   = "cpf"
	maxRunes  = 1_000_000
)

func TestFindGivesEachDocumentItsPositionInCodePoints(t *testing.T) {
	t.Parallel()
	got, err := documentscan.Find("😀 " + cpf + ", 😀" + cnpj)
	if err != nil {
		t.Fatal(err)
	}
	want := []documentscan.DocumentMatch{
		{Type: cpfType, Value: cpf, Start: 2, End: 13},
		{Type: "cnpj", Value: cnpjValue, Start: 16, End: 34},
	}
	assertMatches(t, got, want)
}

func TestMaskCoversEachDocumentAndKeepsTheRest(t *testing.T) {
	t.Parallel()
	got, err := documentscan.Mask("a " + cpf + "\n" + cnpj + " b")
	if err != nil || got != "a ***.868.097-**\n**.***.***/****-** b" {
		t.Errorf("Mask = %q, %v", got, err)
	}
}

func TestMaskWithNoDocumentKeepsTheText(t *testing.T) {
	t.Parallel()
	for _, text := range []string{"", "nothing here", "***.868.097-** **.***.***/****-**"} {
		got, err := documentscan.Mask(text)
		if err != nil || got != text {
			t.Errorf("Mask(%q) = %q, %v", text, got, err)
		}
	}
}

func TestFindWithNoDocumentGivesAnEmptyList(t *testing.T) {
	t.Parallel()
	got, err := documentscan.Find("")
	if err != nil || got == nil || len(got) != 0 {
		t.Errorf("Find(\"\") = %#v, %v; want an empty, non-nil list", got, err)
	}
}

func TestGoesOnFromThePositionNextToARefusedCandidate(t *testing.T) {
	t.Parallel()
	got, err := documentscan.Find("172.868.097-26." + cpf)
	if err != nil {
		t.Fatal(err)
	}
	assertMatches(t, got, []documentscan.DocumentMatch{{Type: cpfType, Value: cpf, Start: 15, End: 26}})

	got, err = documentscan.Find("00000000000000 111.111.111-11")
	if err != nil || len(got) != 0 {
		t.Errorf("zeros and repeated digits: got %v, %v; want none", got, err)
	}
}

func TestFindsDocumentsInEveryFormWithTheRightBorders(t *testing.T) {
	t.Parallel()
	cases := map[string]string{
		"172868097-25":        cpf,
		"17286809725":         cpf,
		"172.86809725":        cpf,
		"17286809725é":        cpf,
		"é17286809725":        cpf,
		"/users/17286809725/": cpf,
		"cpf=17286809725&x=1": cpf,
		"12abc34501de35":      cnpjValue,
		"12abc.34501de35":     cnpjValue,
		"12ABC34501DE35x":     "",
		"x12ABC34501DE35":     "",
		"1728680972A":         "",
		"12-ABC.345/01DE-35":  "",
		"172868097251":        "",
		"a17286809725":        "",
		"17286809725a":        "",
		"172 868 097 25":      "",
		"47.300.005/0001-02":  "",
	}
	for text, value := range cases {
		assertFinds(t, text, value)
	}
}

// assertFinds checks that Find on text returns the one value, or nothing when value is "".
func assertFinds(t *testing.T, text, value string) {
	t.Helper()
	got, err := documentscan.Find(text)
	if err != nil {
		t.Fatalf("Find(%q): %v", text, err)
	}
	if value == "" {
		if len(got) != 0 {
			t.Errorf("Find(%q) = %v; want none", text, got)
		}
		return
	}
	if len(got) != 1 || got[0].Value != value {
		t.Errorf("Find(%q) = %v; want %s", text, got, value)
	}
}

func TestRefusesWhatIsNotTextWithDocumentScanR1(t *testing.T) {
	t.Parallel()
	for _, value := range []string{"\xff", "a\xed\xa0\x80", "\xc3"} {
		_, err := documentscan.Find(value)
		assertInvalidText(t, "documentScan.find", err)
		_, err = documentscan.Mask(value)
		assertInvalidText(t, "documentScan.mask", err)
	}
}

func TestTakesOneMillionCodePointsAndRefusesOneMore(t *testing.T) {
	t.Parallel()
	tail := " " + cpf
	text := strings.Repeat("😀", maxRunes-len([]rune(tail))) + tail
	got, err := documentscan.Find(text)
	if err != nil {
		t.Fatal(err)
	}
	assertMatches(t, got, []documentscan.DocumentMatch{
		{Type: cpfType, Value: cpf, Start: maxRunes - 11, End: maxRunes},
	})

	_, err = documentscan.Find(text + " ")
	assertInvalidText(t, "documentScan.find", err)
	_, err = documentscan.Mask(text + " ")
	assertInvalidText(t, "documentScan.mask", err)
}

func TestFindsFastOnTextFullOfNearMatches(t *testing.T) {
	t.Parallel()
	start := time.Now()
	got, err := documentscan.Find(strings.Repeat("172.868.097-26.", 60_000))
	if err != nil || len(got) != 0 {
		t.Errorf("Find near matches = %v, %v; want none", got, err)
	}
	if elapsed := time.Since(start); elapsed > 5*time.Second {
		t.Errorf("Find took %v; want under 5s", elapsed)
	}
}

func assertMatches(t *testing.T, got, want []documentscan.DocumentMatch) {
	t.Helper()
	if len(got) != len(want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("match %d = %v, want %v", i, got[i], want[i])
		}
	}
}

func assertInvalidText(t *testing.T, fn string, err error) {
	t.Helper()
	var e *brasilinterface.Error
	if !errors.As(err, &e) || e.Kind != brasilinterface.KindInvalidInput ||
		e.Function != fn || e.Rule != "documentScan.R1" {
		t.Errorf("%s: got %v, want invalid_input documentScan.R1", fn, err)
	}
}
