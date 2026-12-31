// Package termination calculates itemized CLT termination pay components as a calculation aid only, not legal advice.
package termination

import (
	"fmt"
	"math/big"
	"regexp"
	"strconv"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const (
	fnCalculate = "termination.calculate"
	ruleInput   = "termination.R1"
	ruleEnum    = "termination.R2"

	typeWithoutCause = "dismissal_without_cause"
	typeForCause     = "dismissal_for_cause"
	typeResignation  = "resignation"
	typeMutual       = "mutual_agreement"

	noticeWorked      = "worked"
	noticeIndemnified = "indemnified"
	noticeWaived      = "waived"
)

var (
	decimalRe = regexp.MustCompile(`^(?:0|[1-9]\d{0,14})(?:\.\d{1,2})?$`)
	dateRe    = regexp.MustCompile(`^(\d{4})-(\d{2})-(\d{2})$`)
)

// Input holds the fields Calculate takes (termination.R1).
type Input struct {
	GrossSalary            string  `json:"grossSalary"`
	AdmissionDate          string  `json:"admissionDate"`
	TerminationDate        string  `json:"terminationDate"`
	TerminationType        string  `json:"terminationType"`
	NoticeMode             string  `json:"noticeMode"`
	ExpiredVacationPeriods *int64  `json:"expiredVacationPeriods,omitempty"`
	FgtsBalance            *string `json:"fgtsBalance,omitempty"`
}

// Result holds the itemized CLT termination pay components (calculation aid only, not legal advice).
type Result struct {
	SalaryBalance             string `json:"salaryBalance"`
	NoticeDays                int    `json:"noticeDays"`
	NoticePay                 string `json:"noticePay"`
	ThirteenthProportional    string `json:"thirteenthProportional"`
	ProportionalVacation      string `json:"proportionalVacation"`
	ProportionalVacationThird string `json:"proportionalVacationThird"`
	ExpiredVacation           string `json:"expiredVacation"`
	ExpiredVacationThird      string `json:"expiredVacationThird"`
	TotalGross                string `json:"totalGross"`
	FgtsFine                  string `json:"fgtsFine"`
}

type ymd struct {
	y int
	m int
	d int
}

type parsedInput struct {
	gross       *big.Int
	adm         ymd
	term        ymd
	ttype       string
	noticeMode  string
	expPeriods  *big.Int
	fgtsBalance *big.Int
}

// Calculate computes itemized CLT termination pay components (calculation aid only, not legal advice).
// A nil in is refused by termination.R1.
func Calculate(in *Input) (Result, error) {
	p, err := validateInput(in)
	if err != nil {
		return Result{}, err
	}

	daysWorked := salaryDaysWorked(p.adm, p.term)
	salaryBalance := divHalfUp(mulInt(p.gross, daysWorked), 30)

	noticeDays, noticePay, effEnd := noticeCalc(p.ttype, p.noticeMode, p.gross, p.adm, p.term)
	thirteenth, propVac := accruedCalc(p.ttype, p.gross, p.adm, p.term, effEnd)

	propVacThird := divHalfUp(propVac, 3)
	expVac := new(big.Int).Mul(p.gross, p.expPeriods)
	expVacThird := divHalfUp(expVac, 3)

	totalGross := sumBig(salaryBalance, noticePay, thirteenth, propVac, propVacThird, expVac, expVacThird)
	fgtsFine := fgtsFineCalc(p.ttype, p.fgtsBalance)

	return Result{
		SalaryBalance:             formatCents(salaryBalance),
		NoticeDays:                noticeDays,
		NoticePay:                 formatCents(noticePay),
		ThirteenthProportional:    formatCents(thirteenth),
		ProportionalVacation:      formatCents(propVac),
		ProportionalVacationThird: formatCents(propVacThird),
		ExpiredVacation:           formatCents(expVac),
		ExpiredVacationThird:      formatCents(expVacThird),
		TotalGross:                formatCents(totalGross),
		FgtsFine:                  formatCents(fgtsFine),
	}, nil
}

func salaryDaysWorked(adm, term ymd) int {
	sameMonth := adm.y == term.y && adm.m == term.m
	if term.d == daysInMonth(term.y, term.m) && (!sameMonth || adm.d == 1) {
		return 30
	}
	if sameMonth {
		return min(term.d-adm.d+1, 30)
	}
	return min(term.d, 30)
}

func validateInput(in *Input) (parsedInput, error) {
	if in == nil {
		return parsedInput{}, invalidArg("fields", ruleInput, "fields must be a record")
	}
	gross, err := parseCents("grossSalary", in.GrossSalary)
	if err != nil {
		return parsedInput{}, err
	}
	adm, err := parseDate("admissionDate", in.AdmissionDate)
	if err != nil {
		return parsedInput{}, err
	}
	term, err := parseDate("terminationDate", in.TerminationDate)
	if err != nil {
		return parsedInput{}, err
	}
	if toEpochDays(term) < toEpochDays(adm) {
		return parsedInput{}, invalidArg(
			"terminationDate", ruleInput, "terminationDate must be on or after admissionDate",
		)
	}
	if !isTerminationType(in.TerminationType) {
		return parsedInput{}, invalidArg("terminationType", ruleEnum, "invalid terminationType")
	}
	if !isNoticeMode(in.NoticeMode) {
		return parsedInput{}, invalidArg("noticeMode", ruleEnum, "invalid noticeMode")
	}
	p := parsedInput{gross: gross, adm: adm, term: term, ttype: in.TerminationType, noticeMode: in.NoticeMode}
	err = parseOptionals(in, &p)
	return p, err
}

func parseOptionals(in *Input, p *parsedInput) error {
	p.expPeriods = big.NewInt(0)
	if in.ExpiredVacationPeriods != nil {
		if *in.ExpiredVacationPeriods < 0 {
			return invalidArg(
				"expiredVacationPeriods", ruleInput, "expiredVacationPeriods must be a non-negative integer",
			)
		}
		p.expPeriods = big.NewInt(*in.ExpiredVacationPeriods)
	}
	p.fgtsBalance = big.NewInt(0)
	if in.FgtsBalance != nil {
		var err error
		p.fgtsBalance, err = parseCents("fgtsBalance", *in.FgtsBalance)
		if err != nil {
			return err
		}
	}
	return nil
}

func noticeCalc(ttype, noticeMode string, gross *big.Int, adm, term ymd) (days int, pay *big.Int, effEnd ymd) {
	yrs := completedYears(adm, term)
	switch ttype {
	case typeWithoutCause, typeMutual:
		days = min(90, 30+3*yrs)
	case typeResignation:
		days = 30
	default:
		days = 0
	}

	pay = big.NewInt(0)
	effEnd = term
	if noticeMode == noticeIndemnified {
		switch ttype {
		case typeWithoutCause:
			pay = divHalfUp(mulInt(gross, days), 30)
			effEnd = addDays(term, days)
		case typeMutual:
			pay = divHalfUp(mulInt(gross, days), 60)
			effEnd = addDays(term, days)
		default:
			pay = big.NewInt(0)
		}
	}
	return days, pay, effEnd
}

func accruedCalc(ttype string, gross *big.Int, adm, term, effEnd ymd) (thirteenth, propVac *big.Int) {
	if ttype == typeForCause {
		return big.NewInt(0), big.NewInt(0)
	}
	return thirteenthCalc(gross, adm, term, effEnd), propVacationCalc(gross, adm, term, effEnd)
}

func thirteenthCalc(gross *big.Int, adm, term, effEnd ymd) *big.Int {
	jan1 := ymd{y: term.y, m: 1, d: 1}
	start13 := jan1
	if toEpochDays(adm) > toEpochDays(jan1) {
		start13 = adm
	}
	startM := start13.y*12 + (start13.m - 1)
	endM := effEnd.y*12 + (effEnd.m - 1)
	avos13 := 0
	for ym := startM; ym <= endM; ym++ {
		if monthWorkedDays(ym/12, ym%12+1, start13, effEnd) >= 15 {
			avos13++
		}
	}
	return divHalfUp(mulInt(gross, avos13), 12)
}

func monthWorkedDays(y, m int, start13, effEnd ymd) int64 {
	mStart := ymd{y: y, m: m, d: 1}
	if y == start13.y && m == start13.m {
		mStart = start13
	}
	mEnd := ymd{y: y, m: m, d: daysInMonth(y, m)}
	if y == effEnd.y && m == effEnd.m {
		mEnd = effEnd
	}
	return toEpochDays(mEnd) - toEpochDays(mStart) + 1
}

func propVacationCalc(gross *big.Int, adm, term, effEnd ymd) *big.Int {
	yrsEnd := completedYears(adm, effEnd)
	anniv := addYearsClamped(adm, yrsEnd)
	months := (effEnd.y-anniv.y)*12 + (effEnd.m - anniv.m)
	if effEnd.d < anniv.d {
		months--
	}
	ny := anniv.y + (anniv.m-1+months)/12
	nm := ((anniv.m - 1 + months) % 12) + 1
	nd := min(anniv.d, daysInMonth(ny, nm))
	remDays := toEpochDays(effEnd) - toEpochDays(ymd{y: ny, m: nm, d: nd}) + 1
	avosVac := months + (yrsEnd-completedYears(adm, term))*12
	if remDays >= 15 {
		avosVac++
	}
	return divHalfUp(mulInt(gross, avosVac), 12)
}

func fgtsFineCalc(ttype string, fgtsBalance *big.Int) *big.Int {
	switch ttype {
	case typeWithoutCause:
		return divHalfUp(mulInt(fgtsBalance, 40), 100)
	case typeMutual:
		return divHalfUp(mulInt(fgtsBalance, 20), 100)
	default:
		return big.NewInt(0)
	}
}

func isTerminationType(v string) bool {
	return v == typeWithoutCause || v == typeForCause || v == typeResignation || v == typeMutual
}

func isNoticeMode(v string) bool {
	return v == noticeWorked || v == noticeIndemnified || v == noticeWaived
}

func isLeap(y int) bool {
	return (y%4 == 0 && y%100 != 0) || y%400 == 0
}

func daysInMonth(y, m int) int {
	switch m {
	case 2:
		if isLeap(y) {
			return 29
		}
		return 28
	case 4, 6, 9, 11:
		return 30
	default:
		return 31
	}
}

func parseDate(field, value string) (ymd, error) {
	m := dateRe.FindStringSubmatch(value)
	if m == nil {
		return ymd{}, invalidArg(field, ruleInput, field+" must be an ISO date YYYY-MM-DD")
	}
	y, _ := strconv.Atoi(m[1])
	mo, _ := strconv.Atoi(m[2])
	d, _ := strconv.Atoi(m[3])
	if y < 1 || mo < 1 || mo > 12 || d < 1 || d > daysInMonth(y, mo) {
		return ymd{}, invalidArg(field, ruleInput, field+" is not a valid calendar date")
	}
	return ymd{y: y, m: mo, d: d}, nil
}

func toEpochDays(dt ymd) int64 {
	return calendar.Day(int64(dt.y), int64(dt.m), int64(dt.d))
}

func fromEpochDays(days int64) ymd {
	z := days + 719468
	era := z / 146097
	ofEra := z - era*146097
	yearOfEra := (ofEra - ofEra/1460 + ofEra/36524 - ofEra/146096) / 365
	ofYear := ofEra - (365*yearOfEra + yearOfEra/4 - yearOfEra/100)
	mp := (5*ofYear + 2) / 153
	d := ofYear - (153*mp+2)/5 + 1
	m := mp + 3
	if mp >= 10 {
		m = mp - 9
	}
	y := yearOfEra + era*400
	if m <= 2 {
		y++
	}
	return ymd{y: int(y), m: int(m), d: int(d)}
}

func addDays(dt ymd, n int) ymd {
	return fromEpochDays(toEpochDays(dt) + int64(n))
}

func completedYears(adm, end ymd) int {
	y := end.y - adm.y
	if end.m < adm.m || (end.m == adm.m && end.d < adm.d) {
		y--
	}
	return y
}

func addYearsClamped(dt ymd, years int) ymd {
	y := dt.y + years
	return ymd{y: y, m: dt.m, d: min(dt.d, daysInMonth(y, dt.m))}
}

func parseCents(field, value string) (*big.Int, error) {
	if !decimalRe.MatchString(value) {
		return nil, invalidArg(field, ruleInput, field+" must be a non-negative decimal with at most 2 decimal places")
	}
	intPart, fracPart, _ := strings.Cut(value, ".")
	if len(fracPart) < 2 {
		fracPart += strings.Repeat("0", 2-len(fracPart))
	}
	whole, _ := new(big.Int).SetString(intPart, 10)
	frac, _ := new(big.Int).SetString(fracPart, 10)
	whole.Mul(whole, big.NewInt(100))
	return whole.Add(whole, frac), nil
}

func formatCents(cents *big.Int) string {
	intPart, fracPart := new(big.Int).QuoRem(cents, big.NewInt(100), new(big.Int))
	return fmt.Sprintf("%s.%02d", intPart.String(), fracPart.Int64())
}

func divHalfUp(num *big.Int, den int64) *big.Int {
	sum := new(big.Int).Add(num, big.NewInt(den/2))
	return sum.Quo(sum, big.NewInt(den))
}

func mulInt(a *big.Int, b int) *big.Int {
	return new(big.Int).Mul(a, big.NewInt(int64(b)))
}

func sumBig(vals ...*big.Int) *big.Int {
	total := big.NewInt(0)
	for _, v := range vals {
		total.Add(total, v)
	}
	return total
}

func invalidArg(field, rule, msg string) error {
	return norm.Fail(brasilinterface.KindInvalidArgument, fnCalculate, field, rule, msg)
}
