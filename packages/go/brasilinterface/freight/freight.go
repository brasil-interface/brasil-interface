// Package freight calculates the minimum road freight floor of the ANTT tables (freight.R1-freight.R7, DEC-751).
package freight

import (
	"fmt"
	"regexp"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/calendar"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

const (
	fn         = "freight.calculate"
	ruleTable  = "freight.R5"
	ruleAxles  = "freight.R4"
	fieldAxles = "axles"
	places     = 3
	// cent is one cent in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01.
	cent = 10_000_000
	// An empty return pays 92% of the distance coefficient (freight.R6).
	loadedPercent = 100
	emptyPercent  = 92
)

var distance = regexp.MustCompile(`^(\d{1,6})(?:\.(\d{1,3}))?$`)

// Input is a trip for Calculate.
type Input struct {
	// Date is the day of the trip, YYYY-MM-DD.
	Date string `json:"date"`
	// Table is the ANTT table: A, B, C or D (freight.R5).
	Table string `json:"table"`
	// Cargo is the cargo type, like granel_solido (freight.R5).
	Cargo string `json:"cargo"`
	// Axles is every axle of the vehicle combination, 2 or more (freight.R4).
	Axles int64 `json:"axles"`
	// DistanceKm is the loaded distance, like 300 or 123.4.
	DistanceKm string `json:"distanceKm"`
	// EmptyReturnKm is the distance of the empty return, when its payment is due.
	EmptyReturnKm *string `json:"emptyReturnKm"`
}

// Result is what Calculate returns.
type Result struct {
	// Floor is the minimum freight floor in reais: 3289.82.
	Floor string `json:"floor"`
	// Ccd is the distance coefficient, in reais per kilometre.
	Ccd string `json:"ccd"`
	// Cc is the loading and unloading coefficient, in reais.
	Cc string `json:"cc"`
	// Axles is the axle column used, which can differ from the count asked (freight.R4).
	Axles int64 `json:"axles"`
	// Act is the official act of the table.
	Act string `json:"act"`
	// ValidFrom is the first day of the table.
	ValidFrom string `json:"validFrom"`
	// ValidUntil is the last day of the table.
	ValidUntil string `json:"validUntil"`
}

// Calculate gives the minimum price of a full-load truck trip, by the ANTT table in force on the day (freight.R3,
// freight.R6). The toll is not part of it and is paid on top. The error kind is invalid_input for a bad date,
// out_of_range for a day with no official table in this version, and invalid_argument for any other bad field.
func Calculate(in *Input) (Result, error) {
	if in == nil {
		return Result{}, badArgument("fields", "freight.R1", "fields must not be nil")
	}
	if _, ok := calendar.Parse(in.Date); !ok {
		return Result{}, norm.Fail(
			brasilinterface.KindInvalidInput, fn, "", "freight.R1", "date is not a real YYYY-MM-DD day")
	}
	loaded, empty, err := distances(in)
	if err != nil {
		return Result{}, err
	}
	row, err := rowFor(in)
	if err != nil {
		return Result{}, err
	}
	sum := (loaded*loadedPercent+empty*emptyPercent)*units(row.ccd) + units(row.cc)*cent
	cents := (sum + cent/2) / cent
	return Result{
		Floor:      fmt.Sprintf("%d.%02d", cents/100, cents%100),
		Ccd:        row.ccd,
		Cc:         row.cc,
		Axles:      units(row.axles),
		Act:        row.act,
		ValidFrom:  row.validFrom,
		ValidUntil: row.validUntil,
	}, nil
}

// distances reads the loaded and the empty distance in metres (freight.R2).
func distances(in *Input) (loaded, empty int64, err error) {
	loaded, ok := metres(in.DistanceKm)
	if !ok || loaded == 0 {
		return 0, 0, badArgument("distanceKm", "freight.R2", "distanceKm must be above zero, like 123.4")
	}
	if in.EmptyReturnKm == nil {
		return loaded, 0, nil
	}
	if empty, ok = metres(*in.EmptyReturnKm); !ok {
		return 0, 0, badArgument("emptyReturnKm", "freight.R2", "emptyReturnKm must be like 123.4")
	}
	return loaded, empty, nil
}

// rowFor finds the coefficients in force on the day for the vehicle and the cargo (freight.R3-freight.R5).
func rowFor(in *Input) (*freightRow, error) {
	inForce := filter(freight, func(r *freightRow) bool { return r.validFrom <= in.Date && in.Date <= r.validUntil })
	if len(inForce) == 0 {
		return nil, norm.Fail(
			brasilinterface.KindOutOfRange, fn, "", "freight.R3", "no official table for this date in this version")
	}
	if in.Axles < 2 {
		return nil, badArgument(fieldAxles, ruleAxles, "axles must be 2 or more")
	}
	ofTable := filter(inForce, func(r *freightRow) bool { return r.table == in.Table })
	if len(ofTable) == 0 {
		return nil, badArgument("table", ruleTable, "table must be A, B, C or D")
	}
	ofCargo := filter(ofTable, func(r *freightRow) bool { return r.cargo == in.Cargo })
	if len(ofCargo) == 0 {
		return nil, badArgument("cargo", ruleTable, "unknown cargo type")
	}
	// From fewer to more axles: the last column up to the count asked, or else the first one (freight.R4).
	upTo := filter(ofCargo, func(r *freightRow) bool { return units(r.axles) <= in.Axles })
	if len(upTo) == 0 {
		return &ofCargo[0], nil
	}
	return &upTo[len(upTo)-1], nil
}

func filter(rows []freightRow, keep func(*freightRow) bool) []freightRow {
	var out []freightRow
	for i := range rows {
		if keep(&rows[i]) {
			out = append(out, rows[i])
		}
	}
	return out
}

// metres reads a distance (freight.R2).
func metres(v string) (int64, bool) {
	m := distance.FindStringSubmatch(v)
	if m == nil {
		return 0, false
	}
	return units(m[1] + m[2] + strings.Repeat("0", places-len(m[2]))), true
}

// units reads a decimal known to be good as a whole number of its last place.
func units(v string) int64 {
	var n int64
	for _, c := range strings.Replace(v, ".", "", 1) {
		n = n*10 + int64(c-'0')
	}
	return n
}

func badArgument(field, rule, message string) error {
	return norm.Fail(brasilinterface.KindInvalidArgument, fn, field, rule, message)
}
