// Package testperson creates invented people for tests (testPerson.R1 to R11). The same seed gives the same person in
// every language of the library. Test data only: the CPF, the phone and the name can match those of a real person.
package testperson

import (
	"fmt"
	"strconv"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/check"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// FakePerson is what FromSeed returns. Every field is invented.
type FakePerson struct {
	// Name is the first name and two surnames, without accents.
	Name string `json:"name"`
	// Sex is "F" or "M".
	Sex string `json:"sex"`
	// BirthDate is an ISO date, from 1950 to 2004.
	BirthDate string `json:"birthDate"`
	// MotherName is a female first name and the surname of the mother.
	MotherName string `json:"motherName"`
	// Cpf is 11 digits with the right check digits, of the fiscal region of Uf.
	Cpf string `json:"cpf"`
	// Email is an address at the reserved domain example.com.
	Email string `json:"email"`
	// Phone is a mobile: 11 digits, with the area code of City.
	Phone        string `json:"phone"`
	Street       string `json:"street"`
	Number       string `json:"number"`
	Neighborhood string `json:"neighborhood"`
	// City is the capital of Uf.
	City string `json:"city"`
	// MunicipalityCode is the IBGE code of City.
	MunicipalityCode string `json:"municipalityCode"`
	// Uf is the state of the place.
	Uf string `json:"uf"`
	// Cep is 8 digits, in a range of Uf. It may not exist.
	Cep string `json:"cep"`
}

const (
	fn      = "testPerson.fromSeed"
	modulus = 2147483647
)

// drawer returns the draws of seed (R2): each call takes the next step and returns a whole number from 0 to n - 1.
// Two steps are thrown away before the first draw. The state times 48271 needs 64-bit integers.
func drawer(seed int64) func(n int) int {
	state := seed
	draw := func(n int) int {
		state = state * 48271 % modulus
		return int(state % int64(n))
	}
	draw(1)
	draw(1)
	return draw
}

// FromSeed creates the invented person of seed (testPerson.R1 to R11). seed is a whole number from 1 to 2147483646;
// any other value is invalid_input (testPerson.R1).
func FromSeed(seed int64) (FakePerson, error) {
	if seed < 1 || seed >= modulus {
		return FakePerson{}, norm.Fail(
			brasilinterface.KindInvalidInput, fn, "", "testPerson.R1",
			"seed must be a whole number from 1 to 2147483646",
		)
	}
	draw := drawer(seed)
	female, male, family := names["female"], names["male"], names["family"]
	// The order of the draws is part of the contract (R2): each one is its own statement, in the order of the rules.
	sex, sexNames := "M", male
	if draw(2) == 0 {
		sex, sexNames = "F", female
	}
	first := sexNames[draw(len(sexNames))]
	i := draw(len(family))
	last := family[(i+1+draw(len(family)-1))%len(family)]
	motherName := female[draw(len(female))] + " " + family[i]
	year := 1950 + draw(55)
	month := 1 + draw(12)
	day := 1 + draw(28)
	place := places[draw(len(places))]
	cpf := cpfOf(place.cpfRegion, draw)
	phone := place.ddd + "9" + padded(draw(100_000_000), 8)
	cepStart := numberOf(place.cepStart)
	cep := padded(cepStart+draw(numberOf(place.cepEnd)-cepStart+1), 8)
	number := 1 + draw(9999)
	email := strings.ToLower(first + "." + last + "." + strconv.FormatInt(seed, 10) + "@example.com")
	return FakePerson{
		Name:             first + " " + family[i] + " " + last,
		Sex:              sex,
		BirthDate:        fmt.Sprintf("%d-%02d-%02d", year, month, day),
		MotherName:       motherName,
		Cpf:              cpf,
		Email:            email,
		Phone:            phone,
		Street:           "Rua de Teste",
		Number:           strconv.Itoa(number),
		Neighborhood:     "Bairro de Teste",
		City:             place.city,
		MunicipalityCode: place.municipalityCode,
		Uf:               place.uf,
		Cep:              cep,
	}, nil
}

// cpfOf is a CPF whose ninth digit is the fiscal region of the UF (R7). Its first digit is never that region, so the
// digits are never all the same.
func cpfOf(region string, draw func(int) int) string {
	first := draw(9)
	if first >= check.Value(region[0]) {
		first++
	}
	return withCheckDigit(withCheckDigit(strconv.Itoa(first) + padded(draw(10_000_000), 7) + region))
}

// withCheckDigit is digits with its next check digit appended: Mod11 of the weighted sum, the weights from len + 1
// down to 2 (cpf.R3, cpf.R4).
func withCheckDigit(digits string) string {
	w := make([]int, len(digits))
	for i := range w {
		w[i] = len(digits) + 1 - i
	}
	return digits + strconv.Itoa(check.Mod11(check.WeightedSum(digits, w)))
}

// padded is n as a decimal with at least width digits, with zeros on the left.
func padded(n, width int) string {
	return fmt.Sprintf("%0*d", width, n)
}

// numberOf is the whole number a cell of the table spells. The table is generated, so its cells are digits.
func numberOf(cell string) int {
	n, _ := strconv.Atoi(cell)
	return n
}
