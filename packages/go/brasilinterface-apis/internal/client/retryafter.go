package client

import (
	"math"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// retryAfter reads a Retry-After header: delta-seconds up to 2^31 - 1, or an HTTP date, which gives the time until
// it. Spaces and tabs around the value are not part of it. A date in the past gives 0, and text in neither form
// gives nil (C-NET-3).
func retryAfter(header string) *time.Duration {
	return retryAfterAt(header, time.Now())
}

// retryAfterAt is retryAfter for an HTTP date counted from now, so a test can fix the clock.
func retryAfterAt(header string, now time.Time) *time.Duration {
	v := strings.Trim(header, " \t")
	if secs, err := strconv.ParseUint(v, 10, 31); err == nil {
		d := time.Duration(secs) * time.Second
		return &d
	}
	when, ok := httpDate(v)
	if !ok {
		return nil
	}
	secs := math.Ceil(when.Sub(now).Seconds()) // rounded up to a whole second (C-NET-3): 29.3 s gives 30
	if secs > maxWait {
		return nil
	}
	d := time.Duration(max(secs, 0)) * time.Second
	return &d
}

// The three forms of an HTTP date (RFC 9110, section 5.6.7). Only the second has a two-digit year. The names are
// English and the forms are exact, so no locale or time zone is read.
var httpDates = [...]*regexp.Regexp{
	regexp.MustCompile(`^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), (?P<day>\d{2}) (?P<month>[A-Z][a-z]{2}) ` +
		`(?P<year>\d{4}) (?P<time>\d{2}:\d{2}:\d{2}) GMT$`),
	regexp.MustCompile(`^(?:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday), (?P<day>\d{2})-` +
		`(?P<month>[A-Z][a-z]{2})-(?P<year>\d{2}) (?P<time>\d{2}:\d{2}:\d{2}) GMT$`),
	regexp.MustCompile(`^(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun) (?P<month>[A-Z][a-z]{2}) (?P<day>[ \d]\d) ` +
		`(?P<time>\d{2}:\d{2}:\d{2}) (?P<year>\d{4})$`),
}

// httpDate is the instant of an HTTP date in UTC, or false for text in none of the three forms. time.Parse checks
// the day against the month, so 31 February is false.
func httpDate(v string) (time.Time, bool) {
	for _, re := range httpDates {
		m := re.FindStringSubmatch(v)
		if m == nil {
			continue
		}
		part := func(name string) string { return m[re.SubexpIndex(name)] }
		year := part("year")
		if len(year) == 2 {
			year = strconv.Itoa(fullYear(year))
		}
		when, err := time.Parse("_2 Jan 2006 15:04:05", part("day")+" "+part("month")+" "+year+" "+part("time"))
		// Year 0000 is no valid date (C-NET-3); time.Parse takes it.
		return when, err == nil && when.Year() >= 1
	}
	return time.Time{}, false
}

// fullYear is a two-digit year in this century, or in the last one when that would be more than 50 years ahead.
func fullYear(yy string) int {
	now := time.Now().UTC().Year()
	n, _ := strconv.Atoi(yy) // the regular expression made it two digits
	near := now - now%100 + n
	if near > now+50 {
		return near - 100
	}
	return near
}
