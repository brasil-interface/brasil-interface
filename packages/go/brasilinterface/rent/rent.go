// Package rent adjusts a rent by the accumulated change of a price index, month by month, by the method of the
// Banco Central (rent.R1 to R8). The caller passes the monthly changes; the package holds no index. The product is
// exact, with math/big: no float and no rounding on the way.
package rent

import (
	"fmt"
	"math/big"
	"regexp"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// Adjustment is what Adjust returns. Both fields are decimal strings.
type Adjustment struct {
	// Amount is the adjusted rent, with two places: "1093.00".
	Amount string `json:"amount"`
	// Factor is the accumulated factor of the index, with eight places: "1.09299949".
	Factor string `json:"factor"`
}

const (
	fn           = "rent.adjust"
	factorPlaces = 8
	minMonths    = 12
	maxMonths    = 600
)

var (
	// \d is ASCII digits only in RE2; $ refuses a final newline.
	amountRe = regexp.MustCompile(`^(\d+)(?:\.(\d{1,2}))?$`)
	rateRe   = regexp.MustCompile(`^(-?)(\d{1,3})(?:\.(\d{1,10}))?$`)
	one      = big.NewInt(1e12) // 100%, in units of 1e-10 percent
	scale    = big.NewInt(1e8)  // the factor, in units of 1e-8
	limit    = big.NewInt(1e14) // R8, in centavos
	two      = big.NewInt(2)
)

// Adjust returns the rent adjusted by the accumulated change of a price index, by the method of the Banco Central
// (rent.R4). amount is the rent of today, like "1500.00". monthlyRates lists the change of each month in percent, like
// "0.52", from 12 to 600 months; the BCB SGS series 433 (IPCA) gives them for the IPCA. A fall of the index lowers
// the rent (rent.R7). Errors: invalid_argument for bad monthlyRates, invalid_input for a bad amount, out_of_range for
// a rent of one trillion or more.
func Adjust(amount string, monthlyRates []string) (Adjustment, error) {
	factor, err := factorOf(monthlyRates)
	if err != nil {
		return Adjustment{}, err
	}
	text, ok := norm.Bounded(amount)
	m := amountRe.FindStringSubmatch(text)
	if !ok || m == nil {
		return Adjustment{}, norm.Fail(brasilinterface.KindInvalidInput, fn, "", "rent.R1", "amount is not like 1234.5")
	}
	today, _ := new(big.Int).SetString(m[1]+m[2]+strings.Repeat("0", 2-len(m[2])), 10)
	adjusted := rounded(new(big.Int).Mul(today, factor), scale)
	if today.Cmp(limit) >= 0 || adjusted.Cmp(limit) >= 0 {
		return Adjustment{}, norm.Fail(
			brasilinterface.KindOutOfRange, fn, "", "rent.R8", "the rent is one trillion or more",
		)
	}
	return Adjustment{Amount: decimal(adjusted, 2), Factor: decimal(factor, factorPlaces)}, nil
}

// factorOf is the accumulated factor, the product of 1 + change / 100 over the months (R4), rounded to eight places
// (R5), in units of 1e-8. Null, a wrong item or a count out of range are refused, in that order (R2, R3).
func factorOf(monthlyRates []string) (*big.Int, error) {
	if monthlyRates == nil {
		return nil, rateError()
	}
	growths := make([]*big.Int, 0, len(monthlyRates))
	for _, v := range monthlyRates {
		g := growth(v)
		if g == nil {
			return nil, rateError()
		}
		growths = append(growths, g)
	}
	if n := len(growths); n < minMonths || n > maxMonths {
		return nil, norm.Fail(
			brasilinterface.KindInvalidArgument, fn, "monthlyRates", "rent.R3",
			"monthlyRates must have 12 to 600 months",
		)
	}
	product, span := big.NewInt(1), big.NewInt(1)
	for _, g := range growths {
		product.Mul(product, g)
		span.Mul(span, one)
	}
	return rounded(new(big.Int).Mul(product, scale), span), nil
}

// growth is 1 plus the change of a monthly rate, in units of 1e-10 percent, or nil when v is not a rate above -100
// (R2). The growth is above zero, so the result is never zero or negative.
func growth(v string) *big.Int {
	m := rateRe.FindStringSubmatch(v)
	if m == nil {
		return nil
	}
	rate, _ := new(big.Int).SetString(m[1]+m[2]+m[3]+strings.Repeat("0", 10-len(m[3])), 10)
	g := rate.Add(rate, one)
	if g.Sign() <= 0 {
		return nil
	}
	return g
}

// rateError is rent.R2: monthlyRates is not a list of monthly changes.
func rateError() error {
	return norm.Fail(
		brasilinterface.KindInvalidArgument, fn, "monthlyRates", "rent.R2", "monthlyRates must be a list like 0.52",
	)
}

// rounded is n / d rounded half up, for n and d not negative (R5, R6).
func rounded(n, d *big.Int) *big.Int {
	num := new(big.Int).Add(new(big.Int).Mul(n, two), d)
	return num.Quo(num, new(big.Int).Mul(d, two))
}

// decimal writes units, a whole number, with places places after the point: 109300 with 2 is "1093.00".
func decimal(units *big.Int, places int) string {
	s := fmt.Sprintf("%0*d", places+1, units)
	return s[:len(s)-places] + "." + s[len(s)-places:]
}
