package siconfi

// RreoQuery holds the report inputs for GetRreo (siconfi.R4, siconfi.R7).
type RreoQuery struct {
	Year          int64
	Period        int64
	EntityCode    int64
	StatementType *StatementType
	Annex         *string
}

// RgfQuery holds the report inputs for GetRgf (siconfi.R5, siconfi.R7).
type RgfQuery struct {
	Year          int64
	Period        int64
	EntityCode    int64
	Power         string
	Periodicity   *Periodicity
	StatementType *StatementType
	Annex         *string
}

// DcaQuery holds the report inputs for GetDca (siconfi.R6, siconfi.R7).
type DcaQuery struct {
	Year       int64
	EntityCode int64
	Annex      *string
}
