// Package sped checks the offline envelope structure of unsigned pipe-delimited SPED EFD-ICMS/IPI files.
package sped

import (
	"fmt"
	"maps"
	"slices"
	"strconv"
	"strings"

	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface"
	"github.com/brasil-interface/brasil-interface/packages/go/brasilinterface/internal/norm"
)

// Issue is one structural issue found in an unsigned SPED EFD-ICMS/IPI file.
type Issue struct {
	Line     int    `json:"line"`
	Register string `json:"register"`
	Code     string `json:"code"`
	Message  string `json:"message"`
}

// CheckResult is the result of CheckStructure.
type CheckResult struct {
	Valid     bool    `json:"valid"`
	LineCount int     `json:"lineCount"`
	Issues    []Issue `json:"issues"`
}

type parsedLine struct {
	lineNo   int
	register string
	fields   []string
}

type parsedFile struct {
	rows        []parsedLine
	issues      []Issue
	counts      map[string]int
	blockCounts map[byte]int
}

const (
	fnCheckStructure = "sped.checkStructure"
	regOpening       = "0000"
	regCount         = "9900"
	regBlock9Close   = "9990"
	regClosing       = "9999"
)

// CheckStructure checks the envelope structure, block closers (x990), register counts (9900), and opening dates
// (0000) of an unsigned pipe-delimited SPED EFD-ICMS/IPI file.
// It returns invalid_input when value is empty or whitespace-only (sped.R1).
func CheckStructure(value string) (CheckResult, error) {
	if norm.Trim(value) == "" {
		return CheckResult{}, norm.Fail(
			brasilinterface.KindInvalidInput,
			fnCheckStructure,
			"",
			"sped.R1",
			"SPED content must be a non-empty string",
		)
	}

	normalized := strings.ReplaceAll(value, "\r\n", "\n")
	normalized = strings.TrimSuffix(normalized, "\n")
	lines := strings.Split(normalized, "\n")
	lineCount := len(lines)

	pf := parseLines(lines)
	pf.issues = appendEnvelopeIssues(pf.issues, pf.rows, lineCount)
	pf.issues = appendRowIssues(pf, lineCount)

	return CheckResult{
		Valid:     len(pf.issues) == 0,
		LineCount: lineCount,
		Issues:    pf.issues,
	}, nil
}

// parseLines parses framing and register codes across all lines and gathers register and block counts (sped.R2).
func parseLines(lines []string) parsedFile {
	pf := parsedFile{
		rows:        make([]parsedLine, 0, len(lines)),
		issues:      make([]Issue, 0),
		counts:      make(map[string]int),
		blockCounts: make(map[byte]int),
	}

	for i, raw := range lines {
		row, issue, hasIssue := parseLine(i+1, raw)
		if hasIssue {
			pf.issues = append(pf.issues, issue)
			continue
		}
		pf.counts[row.register]++
		pf.blockCounts[row.register[0]]++
		pf.rows = append(pf.rows, row)
	}
	return pf
}

// appendRowIssues validates rows 0000, 9900, x990, and 9999, plus missing 9900 entries (sped.R4 to R7).
func appendRowIssues(pf parsedFile, lineCount int) []Issue {
	issues := pf.issues
	seen9900 := make(map[string]bool)

	for _, row := range pf.rows {
		issues = checkRow(issues, row, pf, seen9900, lineCount)
	}

	if pf.counts[regCount] > 0 {
		for _, reg := range slices.Sorted(maps.Keys(pf.counts)) {
			if !seen9900[reg] {
				issues = append(issues, Issue{
					Line:     0,
					Register: reg,
					Code:     "missing_register_count",
					Message:  "missing 9900 count for register " + reg,
				})
			}
		}
	}
	return issues
}

// parseLine checks framing and the register code of one line (sped.R2).
func parseLine(lineNo int, raw string) (parsedLine, Issue, bool) {
	if len(raw) < 2 || !strings.HasPrefix(raw, "|") || !strings.HasSuffix(raw, "|") {
		return parsedLine{}, Issue{
			Line:     lineNo,
			Register: "",
			Code:     "bad_framing",
			Message:  "line must start and end with '|'",
		}, true
	}

	fields := strings.Split(raw[1:len(raw)-1], "|")
	reg := fields[0]
	if !isRegister(reg) {
		return parsedLine{}, Issue{
			Line:     lineNo,
			Register: reg,
			Code:     "bad_register",
			Message:  "invalid register code: " + reg,
		}, true
	}

	return parsedLine{lineNo: lineNo, register: reg, fields: fields}, Issue{}, false
}

// appendEnvelopeIssues checks that the first line is 0000 and the last line is 9999 (sped.R3).
func appendEnvelopeIssues(issues []Issue, parsed []parsedLine, lineCount int) []Issue {
	var firstReg, lastReg string
	if len(parsed) > 0 {
		firstReg = parsed[0].register
		lastReg = parsed[len(parsed)-1].register
	}

	if len(parsed) == 0 || parsed[0].lineNo != 1 || firstReg != regOpening {
		issues = append(issues, Issue{
			Line:     1,
			Register: firstReg,
			Code:     "missing_opening",
			Message:  "first line must be register 0000",
		})
	}
	if len(parsed) == 0 || parsed[len(parsed)-1].lineNo != lineCount || lastReg != regClosing {
		issues = append(issues, Issue{
			Line:     lineCount,
			Register: lastReg,
			Code:     "missing_closing",
			Message:  "last line must be register 9999",
		})
	}
	return issues
}

// checkRow checks the rule attached to registers 0000, 9900, x990 and 9999 (sped.R4 to R7).
func checkRow(issues []Issue, row parsedLine, pf parsedFile, seen9900 map[string]bool, lineCount int) []Issue {
	switch {
	case row.register == regOpening:
		if issue, ok := checkDateRange(row); ok {
			return append(issues, issue)
		}
	case row.register == regCount:
		return appendRegisterCountIssues(issues, row, pf.counts, seen9900)
	case strings.HasSuffix(row.register, "990"):
		if issue, ok := checkBlockCloser(row, pf.blockCounts); ok {
			return append(issues, issue)
		}
	case row.register == regClosing:
		if issue, ok := checkTotalCount(row, lineCount, "line_count_mismatch", "line count mismatch"); ok {
			return append(issues, issue)
		}
	default:
	}
	return issues
}

// checkDateRange validates DT_INI and DT_FIN when both are 8-digit strings (sped.R7).
func checkDateRange(row parsedLine) (Issue, bool) {
	dtIniRaw := fieldAt(row.fields, 3)
	dtFinRaw := fieldAt(row.fields, 4)
	if !isDate8(dtIniRaw) || !isDate8(dtFinRaw) {
		return Issue{}, false
	}

	ini, iniOK := parseDdmmyyyy(dtIniRaw)
	fin, finOK := parseDdmmyyyy(dtFinRaw)
	if !iniOK || !finOK {
		return Issue{
			Line:     row.lineNo,
			Register: regOpening,
			Code:     "invalid_date_range",
			Message:  "invalid DT_INI or DT_FIN date",
		}, true
	}
	if ini > fin {
		return Issue{
			Line:     row.lineNo,
			Register: regOpening,
			Code:     "invalid_date_range",
			Message:  "DT_INI is after DT_FIN",
		}, true
	}
	return Issue{}, false
}

// appendRegisterCountIssues checks duplicate targets and QTD_REG_BLC against actual counts (sped.R6).
func appendRegisterCountIssues(
	issues []Issue, row parsedLine, counts map[string]int, seen9900 map[string]bool,
) []Issue {
	target := fieldAt(row.fields, 1)
	declaredRaw := fieldAt(row.fields, 2)
	if seen9900[target] {
		issues = append(issues, Issue{
			Line:     row.lineNo,
			Register: regCount,
			Code:     "duplicate_register_count",
			Message:  "duplicate 9900 count for register " + target,
		})
	} else {
		seen9900[target] = true
	}
	actual := counts[target]
	if parseNonNegInt(declaredRaw) != actual {
		issues = append(issues, Issue{
			Line:     row.lineNo,
			Register: regCount,
			Code:     "register_count_mismatch",
			Message:  fmt.Sprintf("register %s count mismatch: declared %s, actual %d", target, declaredRaw, actual),
		})
	}
	return issues
}

// checkBlockCloser validates QTD_LIN_X on any block closer ending in 990 (sped.R5).
func checkBlockCloser(row parsedLine, blockCounts map[byte]int) (Issue, bool) {
	blk := row.register[0]
	actual := blockCounts[blk]
	declaredRaw := fieldAt(row.fields, 1)
	if parseNonNegInt(declaredRaw) == actual {
		return Issue{}, false
	}
	code := "block_count_mismatch"
	if row.register == regBlock9Close {
		code = "block9_count_mismatch"
	}
	return Issue{
		Line:     row.lineNo,
		Register: row.register,
		Code:     code,
		Message:  fmt.Sprintf("block %c count mismatch: declared %s, actual %d", blk, declaredRaw, actual),
	}, true
}

// checkTotalCount validates QTD_LIN (sped.R4).
func checkTotalCount(row parsedLine, actual int, code, label string) (Issue, bool) {
	declaredRaw := fieldAt(row.fields, 1)
	if parseNonNegInt(declaredRaw) != actual {
		return Issue{
			Line:     row.lineNo,
			Register: row.register,
			Code:     code,
			Message:  fmt.Sprintf("%s: declared %s, actual %d", label, declaredRaw, actual),
		}, true
	}
	return Issue{}, false
}

func fieldAt(fields []string, idx int) string {
	if idx < len(fields) {
		return fields[idx]
	}
	return ""
}

func isRegister(s string) bool {
	if len(s) != 4 {
		return false
	}
	for i := range 4 {
		c := s[i]
		isDigit := c >= '0' && c <= '9'
		isUpper := c >= 'A' && c <= 'Z'
		if !isDigit && !isUpper {
			return false
		}
	}
	return true
}

func parseNonNegInt(s string) int {
	if s == "" || !norm.Digits(s) {
		return -1
	}
	n, err := strconv.Atoi(s)
	if err != nil {
		return -1
	}
	return n
}

func isDate8(s string) bool {
	return len(s) == 8 && norm.Digits(s)
}

func isLeap(y int) bool {
	return (y%4 == 0 && y%100 != 0) || y%400 == 0
}

func daysInMonth(y, m int) int {
	if m == 2 {
		if isLeap(y) {
			return 29
		}
		return 28
	}
	if m == 4 || m == 6 || m == 9 || m == 11 {
		return 30
	}
	return 31
}

func parseDdmmyyyy(s string) (int, bool) {
	d := int(s[0]-'0')*10 + int(s[1]-'0')
	mo := int(s[2]-'0')*10 + int(s[3]-'0')
	y := int(s[4]-'0')*1000 + int(s[5]-'0')*100 + int(s[6]-'0')*10 + int(s[7]-'0')
	if y < 1 || mo < 1 || mo > 12 || d < 1 || d > daysInMonth(y, mo) {
		return 0, false
	}
	return y*10000 + mo*100 + d, true
}
