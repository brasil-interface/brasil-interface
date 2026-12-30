//! The day a procedural deadline in days falls due (`legalDeadline.R1`-`legalDeadline.R14`): business
//! days under the CPC and the CLT, calendar days under the CPP and Lei 9.784/1999.
//!
//! ```
//! use brasil_interface::legal_deadline;
//! assert_eq!(
//!     legal_deadline::get_civil_due_date("2026-03-02", 15, &[]).unwrap(),
//!     "2026-03-23"
//! );
//! ```

use std::collections::HashSet;

use crate::Error;
use crate::calendar::{civil, day, easter, iso_date, parse};
use crate::date::business::Calendar;
use crate::error::{invalid_argument, invalid_input, out_of_range};

/// The last day of the calendar (C-SIG-10).
const LAST_DAY: i64 = day(9999, 12, 31);

/// Options for [`get_civil_due_date_with`]. The default is the national holidays only.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetCivilDueDateOptions {
    /// A UF code, e.g. `"SP"`. Adds that UF's holidays to the national ones.
    pub uf: Option<String>,
    /// Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62).
    pub federal_court: bool,
}

/// Options for [`get_criminal_due_date_with`]. The default is the national holidays only.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetCriminalDueDateOptions {
    /// A UF code, e.g. `"SP"`. Adds that UF's holidays to the national ones.
    pub uf: Option<String>,
    /// Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62).
    pub federal_court: bool,
}

/// Options for [`get_urgent_criminal_due_date_with`]. The default is the national holidays only.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetUrgentCriminalDueDateOptions {
    /// A UF code, e.g. `"SP"`. Adds that UF's holidays to the national ones.
    pub uf: Option<String>,
    /// Adds the holidays of the federal and the superior courts (Lei 5.010/1966, art. 62).
    pub federal_court: bool,
}

/// Options for [`get_administrative_due_date_with`]. The default is the national holidays only.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetAdministrativeDueDateOptions {
    /// A UF code, e.g. `"SP"`. Adds that UF's holidays to the national ones.
    pub uf: Option<String>,
}

/// The days of a year that close every court (R5) and, with `federal`, the federal and superior
/// courts too (R6).
fn court_days(year: i64, federal: bool) -> Vec<i64> {
    let sunday = easter(year);
    let mut days = vec![sunday - 47, day(year, 12, 8)];
    if federal {
        days.extend([
            sunday - 48,
            day(year, 8, 11),
            day(year, 11, 1),
            day(year, 11, 2),
        ]);
        days.extend((0..=4).map(|n| sunday - n));
        days.extend((1..=6).map(|d| day(year, 1, d)));
        days.extend((20..=31).map(|d| day(year, 12, d)));
    }
    days
}

/// The court business days of the options (R5, R6, R9), before `closed_days`.
fn court_calendar(
    function: &'static str,
    uf: Option<&str>,
    federal: bool,
) -> Result<Calendar, Error> {
    Calendar::new(function, "legalDeadline.R9", uf, move |year| {
        court_days(year, federal)
    })
}

/// Whether a day is outside 20 December to 20 January, both included (R8).
fn outside_recess(n: i64) -> bool {
    let (_, month, d) = civil(n);
    (month, d) > (1, 20) && (month, d) < (12, 20)
}

/// The start day and the set of closed days, checked in the order of C-SIG-12: `days` (R2),
/// `closedDays` (R3), then `date` (R1).
fn read(
    function: &'static str,
    date: &str,
    days: i64,
    closed_days: &[&str],
) -> Result<(i64, HashSet<i64>), Error> {
    if days < 1 {
        let message = "days must be a whole number, 1 or more";
        return Err(invalid_argument(
            function,
            "days",
            "legalDeadline.R2",
            message,
        ));
    }
    let closed = closed_days
        .iter()
        .copied()
        .map(parse)
        .collect::<Option<HashSet<i64>>>();
    let message = "closedDays must be a list of dates";
    let closed = closed
        .ok_or_else(|| invalid_argument(function, "closedDays", "legalDeadline.R3", message))?;
    let start = parse(date).ok_or_else(|| invalid_input(function, "legalDeadline.R1"))?;
    Ok((start, closed))
}

/// The n-th day after `from` that `counts`, or `from` when `n` is 0. Each day that counts is at least
/// one day away, so when fewer days are left up to 9999-12-31 the walk stops at once with the day
/// after it (R14), which [`due`] refuses. A huge `n` therefore answers at once.
fn nth(from: i64, n: i64, counts: &mut dyn FnMut(i64) -> bool) -> i64 {
    let mut cur = from;
    let mut left = n;
    while left > 0 {
        if left > LAST_DAY - cur {
            return LAST_DAY + 1;
        }
        cur += 1;
        if counts(cur) {
            left -= 1;
        }
    }
    cur
}

/// The ISO date of the day that a walk gave, or `out_of_range` past 9999-12-31 (R14).
fn due(function: &'static str, day: i64) -> Result<String, Error> {
    if day > LAST_DAY {
        let message = "the due day is after 9999-12-31";
        return Err(out_of_range(function, "legalDeadline.R14", message));
    }
    // Always a date: the day is between 0001-01-01 and 9999-12-31.
    Ok(iso_date(day).unwrap_or_default())
}

/// The due day of a deadline in business days, under the CPC and the CLT (`legalDeadline.R7`).
///
/// The start day `date` is not counted, and the due day is (R4). 20 December to 20 January
/// suspends the count (R8). `closed_days` lists the days without court hours that federal and state
/// law do not set, such as municipal holidays, optional days off and suspensions; pass `&[]` for
/// none. These days count as holidays.
///
/// # Errors
///
/// As [`get_civil_due_date_with`].
pub fn get_civil_due_date(date: &str, days: i64, closed_days: &[&str]) -> Result<String, Error> {
    get_civil_due_date_with(date, days, closed_days, GetCivilDueDateOptions::default())
}

/// [`get_civil_due_date`], with the options.
///
/// # Errors
///
/// `invalid_input` for a `date` that is not a real day (R1); `invalid_argument` for `days` below 1
/// (R2), a `closedDays` item that is not a real day (R3), or a UF that is not one of the 27 codes
/// (C-NORM-9); `unsupported` for a UF whose holidays are on hold (R9); `out_of_range` for a due day
/// after 9999-12-31 (R14).
pub fn get_civil_due_date_with(
    date: &str,
    days: i64,
    closed_days: &[&str],
    options: GetCivilDueDateOptions,
) -> Result<String, Error> {
    const FUNCTION: &str = "legalDeadline.getCivilDueDate";
    let GetCivilDueDateOptions { uf, federal_court } = options;
    let mut calendar = court_calendar(FUNCTION, uf.as_deref(), federal_court)?;
    let (start, closed) = read(FUNCTION, date, days, closed_days)?;
    let mut open = |n: i64| outside_recess(n) && calendar.business(n) && !closed.contains(&n);
    due(FUNCTION, nth(start, days, &mut open))
}

/// The due day of a deadline in calendar days, under the CPP (`legalDeadline.R10`, `R11`).
///
/// The count starts on the first court business day after `date` (R10). From then on every day
/// counts, except those of the recess of R8, which suspends 20 December to 20 January. A due day
/// without court hours moves to the next one that has them (R11). `closed_days` is as for
/// [`get_civil_due_date`].
///
/// # Errors
///
/// As [`get_criminal_due_date_with`].
pub fn get_criminal_due_date(date: &str, days: i64, closed_days: &[&str]) -> Result<String, Error> {
    get_criminal_due_date_with(
        date,
        days,
        closed_days,
        GetCriminalDueDateOptions::default(),
    )
}

/// [`get_criminal_due_date`], with the options.
///
/// # Errors
///
/// As [`get_civil_due_date_with`].
pub fn get_criminal_due_date_with(
    date: &str,
    days: i64,
    closed_days: &[&str],
    options: GetCriminalDueDateOptions,
) -> Result<String, Error> {
    let GetCriminalDueDateOptions { uf, federal_court } = options;
    criminal(
        "legalDeadline.getCriminalDueDate",
        date,
        days,
        closed_days,
        uf.as_deref(),
        federal_court,
        true,
    )
}

/// The due day of a criminal deadline that the year-end recess does not suspend.
///
/// This is for the exceptions of CPP art. 798-A: a defendant in custody, Lei Maria da Penha, and
/// urgent measures (`legalDeadline.R8`). Otherwise as [`get_criminal_due_date`].
///
/// # Errors
///
/// As [`get_civil_due_date_with`].
pub fn get_urgent_criminal_due_date(
    date: &str,
    days: i64,
    closed_days: &[&str],
) -> Result<String, Error> {
    get_urgent_criminal_due_date_with(
        date,
        days,
        closed_days,
        GetUrgentCriminalDueDateOptions::default(),
    )
}

/// [`get_urgent_criminal_due_date`], with the options.
///
/// # Errors
///
/// As [`get_civil_due_date_with`].
pub fn get_urgent_criminal_due_date_with(
    date: &str,
    days: i64,
    closed_days: &[&str],
    options: GetUrgentCriminalDueDateOptions,
) -> Result<String, Error> {
    let GetUrgentCriminalDueDateOptions { uf, federal_court } = options;
    criminal(
        "legalDeadline.getUrgentCriminalDueDate",
        date,
        days,
        closed_days,
        uf.as_deref(),
        federal_court,
        false,
    )
}

/// The count of a criminal deadline (R10, R11), for both criminal functions. `recess` is whether
/// 20 December to 20 January suspends it (R8). `function` names the function in an error.
fn criminal(
    function: &'static str,
    date: &str,
    days: i64,
    closed_days: &[&str],
    uf: Option<&str>,
    federal_court: bool,
    recess: bool,
) -> Result<String, Error> {
    let mut calendar = court_calendar(function, uf, federal_court)?;
    let (start, closed) = read(function, date, days, closed_days)?;
    let mut counts = |n: i64| !recess || outside_recess(n);
    let mut open =
        |n: i64| (!recess || outside_recess(n)) && calendar.business(n) && !closed.contains(&n);
    let first = nth(start, 1, &mut open);
    let last = nth(first, days - 1, &mut counts);
    due(function, nth(last - 1, 1, &mut open))
}

/// The due day of a deadline in calendar days, under Lei 9.784/1999, the federal administrative
/// procedure (`legalDeadline.R12`).
///
/// Nothing suspends it, and a due day that is not a business day moves to the next one.
/// `closed_days` is as for [`get_civil_due_date`].
///
/// # Errors
///
/// As [`get_administrative_due_date_with`].
pub fn get_administrative_due_date(
    date: &str,
    days: i64,
    closed_days: &[&str],
) -> Result<String, Error> {
    get_administrative_due_date_with(
        date,
        days,
        closed_days,
        GetAdministrativeDueDateOptions::default(),
    )
}

/// [`get_administrative_due_date`], with the options.
///
/// # Errors
///
/// As [`get_civil_due_date_with`], without the court holidays.
pub fn get_administrative_due_date_with(
    date: &str,
    days: i64,
    closed_days: &[&str],
    options: GetAdministrativeDueDateOptions,
) -> Result<String, Error> {
    const FUNCTION: &str = "legalDeadline.getAdministrativeDueDate";
    let GetAdministrativeDueDateOptions { uf } = options;
    let mut calendar = Calendar::new(FUNCTION, "legalDeadline.R9", uf.as_deref(), |_| Vec::new())?;
    let (start, closed) = read(FUNCTION, date, days, closed_days)?;
    let last = nth(start, days, &mut |_: i64| true);
    let mut open = |n: i64| calendar.business(n) && !closed.contains(&n);
    due(FUNCTION, nth(last - 1, 1, &mut open))
}

#[cfg(test)]
mod tests;
