//! CLT termination pay calculation aid (`termination.R1`-`termination.R7`).
//!
//! Itemized calculation aid for four settled contract endings (`dismissal_without_cause`,
//! `dismissal_for_cause`, `resignation`, `mutual_agreement`). Not legal advice.
//!
//! ```
//! use brasil_interface::termination::{self, TerminationInput};
//! let res = termination::calculate(&TerminationInput {
//!     gross_salary: "3000.00".to_owned(),
//!     admission_date: "2024-01-15".to_owned(),
//!     termination_date: "2026-06-15".to_owned(),
//!     termination_type: "dismissal_without_cause".to_owned(),
//!     notice_mode: "indemnified".to_owned(),
//!     expired_vacation_periods: None,
//!     fgts_balance: Some("7200.00".to_owned()),
//! })
//! .unwrap();
//! assert_eq!(res.total_gross, "8850.00");
//! assert_eq!(res.fgts_fine, "2880.00");
//! ```

use crate::{Error, calendar, error::invalid_argument, norm::all_digits};

const FUNCTION: &str = "termination.calculate";

/// Input fields for [`calculate`] (`termination.R1`, `termination.R2`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TerminationInput {
    /// Monthly gross salary as a non-negative decimal string (up to 15 integer and 2 fraction digits).
    pub gross_salary: String,
    /// Admission date in ISO `YYYY-MM-DD` format.
    pub admission_date: String,
    /// Termination date in ISO `YYYY-MM-DD` format, on or after `admission_date`.
    pub termination_date: String,
    /// One of `dismissal_without_cause`, `dismissal_for_cause`, `resignation`, or `mutual_agreement`.
    pub termination_type: String,
    /// One of `worked`, `indemnified`, or `waived`.
    pub notice_mode: String,
    /// Number of expired vacation periods (a non-negative integer).
    pub expired_vacation_periods: Option<i64>,
    /// FGTS balance as a non-negative decimal string (up to 15 integer and 2 fraction digits).
    pub fgts_balance: Option<String>,
}

/// Itemized result of [`calculate`] (calculation aid only, not legal advice).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TerminationResult {
    /// Salary balance for the termination month (`termination.R3`).
    pub salary_balance: String,
    /// Proportional notice period in days (`termination.R4`).
    pub notice_days: i64,
    /// Indemnified notice pay (`termination.R4`).
    pub notice_pay: String,
    /// Proportional 13th salary (`termination.R5`).
    pub thirteenth_proportional: String,
    /// Proportional vacation pay (`termination.R6`).
    pub proportional_vacation: String,
    /// Constitutional 1/3 on proportional vacation (`termination.R6`).
    pub proportional_vacation_third: String,
    /// Expired vacation pay (`termination.R6`).
    pub expired_vacation: String,
    /// Constitutional 1/3 on expired vacation (`termination.R6`).
    pub expired_vacation_third: String,
    /// Sum of all termination pay components, excluding `fgts_fine` (`termination.R7`).
    pub total_gross: String,
    /// FGTS fine: 40%, 20%, or 0% of `fgts_balance` (`termination.R7`).
    pub fgts_fine: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Ymd {
    y: i64,
    m: i64,
    d: i64,
}

const fn days_in_month(y: i64, m: i64) -> i64 {
    let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    if m == 2 {
        if leap { 29 } else { 28 }
    } else if matches!(m, 4 | 6 | 9 | 11) {
        30
    } else {
        31
    }
}

const fn ymd(y: i64, m: i64, d: i64) -> Ymd {
    Ymd { y, m, d }
}

const fn bad_arg(field: &'static str, rule: &'static str, msg: &'static str) -> Error {
    invalid_argument(FUNCTION, field, rule, msg)
}

fn parse_date(field: &'static str, value: &str) -> Result<Ymd, Error> {
    let day = calendar::parse(value)
        .ok_or_else(|| bad_arg(field, "termination.R1", "must be ISO date YYYY-MM-DD"))?;
    let (y, m, d) = calendar::civil(day);
    Ok(ymd(y, m, d))
}

const fn to_epoch_days(dt: Ymd) -> i64 {
    calendar::day(dt.y, dt.m, dt.d)
}

const fn add_days(dt: Ymd, n: i64) -> Ymd {
    let (y, m, d) = calendar::civil(to_epoch_days(dt) + n);
    ymd(y, m, d)
}

const fn completed_years(adm: Ymd, end: Ymd) -> i64 {
    let mut y = end.y - adm.y;
    if end.m < adm.m || (end.m == adm.m && end.d < adm.d) {
        y -= 1;
    }
    y
}

const fn add_years_clamped(dt: Ymd, years: i64) -> Ymd {
    let y = dt.y + years;
    let max_d = days_in_month(y, dt.m);
    ymd(y, dt.m, if dt.d > max_d { max_d } else { dt.d })
}

fn parse_cents(field: &'static str, value: &str) -> Result<u128, Error> {
    let err = || bad_arg(field, "termination.R1", "invalid decimal amount");
    let (int_part, frac_part) = value
        .split_once('.')
        .map_or((value, None), |(i, f)| (i, Some(f)));
    let int_ok = int_part == "0"
        || ((1..=15).contains(&int_part.len())
            && !int_part.starts_with('0')
            && all_digits(int_part));
    if !int_ok {
        return Err(err());
    }
    let cents = match frac_part {
        None => 0,
        Some(f) if (1..=2).contains(&f.len()) && all_digits(f) => {
            let parsed = f.parse::<u128>().unwrap_or(0);
            if f.len() == 1 { parsed * 10 } else { parsed }
        }
        Some(_) => return Err(err()),
    };
    Ok(int_part.parse::<u128>().unwrap_or(0) * 100 + cents)
}

fn format_cents(cents: u128) -> String {
    format!("{}.{:02}", cents / 100, cents % 100)
}

const fn div_half_up(num: u128, den: u128) -> u128 {
    (num + den / 2) / den
}

fn to_u128(n: i64) -> u128 {
    u128::from(n.max(0).unsigned_abs())
}

fn accrued_thirteenth_and_vacation(adm: Ymd, term: Ymd, eff_end: Ymd, gross: u128) -> (u128, u128) {
    let jan1 = ymd(term.y, 1, 1);
    let start13 = if to_epoch_days(adm) > to_epoch_days(jan1) {
        adm
    } else {
        jan1
    };
    let (s_idx, e_idx) = (
        start13.y * 12 + start13.m - 1,
        eff_end.y * 12 + eff_end.m - 1,
    );
    let avos13: i64 = (s_idx..=e_idx)
        .filter(|&idx| {
            let (cy, cm) = (idx.div_euclid(12), idx.rem_euclid(12) + 1);
            let ms = if idx == s_idx {
                start13
            } else {
                ymd(cy, cm, 1)
            };
            let me = if idx == e_idx {
                eff_end
            } else {
                ymd(cy, cm, days_in_month(cy, cm))
            };
            to_epoch_days(me) - to_epoch_days(ms) + 1 >= 15
        })
        .count()
        .try_into()
        .unwrap_or(0);
    let thirteenth = div_half_up(gross * to_u128(avos13), 12);

    let (yrs_term, yrs_end) = (completed_years(adm, term), completed_years(adm, eff_end));
    let anniv = add_years_clamped(adm, yrs_end);
    let mut months = (eff_end.y - anniv.y) * 12 + (eff_end.m - anniv.m);
    if eff_end.d < anniv.d {
        months -= 1;
    }
    let total_months = anniv.m - 1 + months;
    let (ny, nm) = (
        anniv.y + total_months.div_euclid(12),
        total_months.rem_euclid(12) + 1,
    );
    let anchor = ymd(ny, nm, anniv.d.min(days_in_month(ny, nm)));
    let rem_days = to_epoch_days(eff_end) - to_epoch_days(anchor) + 1;
    let avos_vac = months + i64::from(rem_days >= 15) + (yrs_end - yrs_term) * 12;
    (thirteenth, div_half_up(gross * to_u128(avos_vac), 12))
}

struct Parsed<'a> {
    gross: u128,
    adm: Ymd,
    term: Ymd,
    ttype: &'a str,
    notice_mode: &'a str,
    exp_vac_periods: u128,
    fgts_balance: u128,
}

const TERMINATION_TYPES: [&str; 4] = [
    "dismissal_without_cause",
    "dismissal_for_cause",
    "resignation",
    "mutual_agreement",
];
const NOTICE_MODES: [&str; 3] = ["worked", "indemnified", "waived"];

fn parse_input(fields: &TerminationInput) -> Result<Parsed<'_>, Error> {
    let gross = parse_cents("grossSalary", &fields.gross_salary)?;
    let adm = parse_date("admissionDate", &fields.admission_date)?;
    let term = parse_date("terminationDate", &fields.termination_date)?;
    if to_epoch_days(term) < to_epoch_days(adm) {
        return Err(bad_arg(
            "terminationDate",
            "termination.R1",
            "before admissionDate",
        ));
    }
    let ttype = fields.termination_type.as_str();
    if !TERMINATION_TYPES.contains(&ttype) {
        return Err(bad_arg("terminationType", "termination.R2", "invalid"));
    }
    let notice_mode = fields.notice_mode.as_str();
    if !NOTICE_MODES.contains(&notice_mode) {
        return Err(bad_arg("noticeMode", "termination.R2", "invalid"));
    }
    let exp_vac_periods =
        u128::try_from(fields.expired_vacation_periods.unwrap_or(0)).map_err(|_| {
            bad_arg(
                "expiredVacationPeriods",
                "termination.R1",
                "must be a non-negative integer",
            )
        })?;
    let fgts_balance = fields
        .fgts_balance
        .as_deref()
        .map_or(Ok(0), |s| parse_cents("fgtsBalance", s))?;
    Ok(Parsed {
        gross,
        adm,
        term,
        ttype,
        notice_mode,
        exp_vac_periods,
        fgts_balance,
    })
}

/// Computes itemized CLT termination pay components (`termination.R1`-`termination.R7`).
/// Calculation aid only, not legal advice.
///
/// # Errors
///
/// Returns [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) when an input
/// field fails validation (`termination.R1`, `termination.R2`).
pub fn calculate(fields: &TerminationInput) -> Result<TerminationResult, Error> {
    let p = parse_input(fields)?;
    let same_month = p.adm.y == p.term.y && p.adm.m == p.term.m;
    let days_worked =
        if p.term.d == days_in_month(p.term.y, p.term.m) && (!same_month || p.adm.d == 1) {
            30
        } else if same_month {
            (p.term.d - p.adm.d + 1).min(30)
        } else {
            p.term.d.min(30)
        };
    let salary_balance = div_half_up(p.gross * to_u128(days_worked), 30);
    let yrs = completed_years(p.adm, p.term);
    let notice_days = match p.ttype {
        "dismissal_without_cause" | "mutual_agreement" => 30 + 3 * yrs.min(20),
        "resignation" => 30,
        _ => 0,
    };
    let (notice_pay, eff_end) = match (p.notice_mode, p.ttype) {
        ("indemnified", "dismissal_without_cause") => (
            div_half_up(p.gross * to_u128(notice_days), 30),
            add_days(p.term, notice_days),
        ),
        ("indemnified", "mutual_agreement") => (
            div_half_up(p.gross * to_u128(notice_days), 60),
            add_days(p.term, notice_days),
        ),
        _ => (0, p.term),
    };
    let (thirteenth, prop_vac) = if p.ttype == "dismissal_for_cause" {
        (0, 0)
    } else {
        accrued_thirteenth_and_vacation(p.adm, p.term, eff_end, p.gross)
    };
    let prop_vac_third = div_half_up(prop_vac, 3);
    // At most 10^17 cents times 2^63 periods, so no u128 below overflows.
    let exp_vac = p.gross * p.exp_vac_periods;
    let exp_vac_third = div_half_up(exp_vac, 3);
    let parts = [
        salary_balance,
        notice_pay,
        thirteenth,
        prop_vac,
        prop_vac_third,
        exp_vac,
        exp_vac_third,
    ];
    let total_gross: u128 = parts.into_iter().sum();
    let fgts_fine = match p.ttype {
        "dismissal_without_cause" => div_half_up(p.fgts_balance * 40, 100),
        "mutual_agreement" => div_half_up(p.fgts_balance * 20, 100),
        _ => 0,
    };
    Ok(TerminationResult {
        salary_balance: format_cents(salary_balance),
        notice_days,
        notice_pay: format_cents(notice_pay),
        thirteenth_proportional: format_cents(thirteenth),
        proportional_vacation: format_cents(prop_vac),
        proportional_vacation_third: format_cents(prop_vac_third),
        expired_vacation: format_cents(exp_vac),
        expired_vacation_third: format_cents(exp_vac_third),
        total_gross: format_cents(total_gross),
        fgts_fine: format_cents(fgts_fine),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ErrorKind;

    fn base_input() -> TerminationInput {
        TerminationInput {
            gross_salary: "3000.00".to_owned(),
            admission_date: "2024-01-15".to_owned(),
            termination_date: "2026-06-15".to_owned(),
            termination_type: "dismissal_without_cause".to_owned(),
            notice_mode: "indemnified".to_owned(),
            expired_vacation_periods: None,
            fgts_balance: Some("7200.00".to_owned()),
        }
    }

    fn with_input(f: impl FnOnce(&mut TerminationInput)) -> TerminationInput {
        let mut input = base_input();
        f(&mut input);
        input
    }

    fn summary(r: &TerminationResult) -> String {
        format!(
            "{}|{}|{}|{}|{}|{}|{}|{}|{}|{}",
            r.salary_balance,
            r.notice_days,
            r.notice_pay,
            r.thirteenth_proportional,
            r.proportional_vacation,
            r.proportional_vacation_third,
            r.expired_vacation,
            r.expired_vacation_third,
            r.total_gross,
            r.fgts_fine,
        )
    }

    #[test]
    fn computes_termination_cases() {
        let cases = [
            "3000.00,2024-01-15,2026-06-15,dismissal_without_cause,indemnified,,7200.00=1500.00|36|3600.00|1750.00|1500.00|500.00|0.00|0.00|8850.00|2880.00",
            "3000.00,2024-01-15,2026-06-15,mutual_agreement,indemnified,,7200.00=1500.00|36|1800.00|1750.00|1500.00|500.00|0.00|0.00|7050.00|1440.00",
            "3000.00,2024-01-15,2026-06-15,resignation,worked,,7200.00=1500.00|30|0.00|1500.00|1250.00|416.67|0.00|0.00|4666.67|0.00",
            "3000.00,2024-01-15,2026-06-15,dismissal_for_cause,waived,1,=1500.00|0|0.00|0.00|0.00|0.00|3000.00|1000.00|5500.00|0.00",
            "3000.5,2000-02-29,2026-03-31,dismissal_without_cause,worked,0,=3000.50|90|0.00|750.13|250.04|83.35|0.00|0.00|4084.02|0.00",
            "3000.00,2026-06-10,2026-06-24,resignation,worked,,=1500.00|30|0.00|250.00|250.00|83.33|0.00|0.00|2083.33|0.00",
            "3000.00,2025-01-10,2025-12-20,dismissal_without_cause,indemnified,,=2000.00|30|3000.00|3250.00|3000.00|1000.00|0.00|0.00|12250.00|0.00",
            "0,2024-02-29,2025-02-28,resignation,worked,0,0=0.00|30|0.00|0.00|0.00|0.00|0.00|0.00|0.00|0.00",
            "3000,2024-01-20,2026-06-15,resignation,worked,,=1500.00|30|0.00|1500.00|1250.00|416.67|0.00|0.00|4666.67|0.00",
            "3000.00,2024-02-01,2024-02-29,resignation,worked,,=3000.00|30|0.00|250.00|250.00|83.33|0.00|0.00|3583.33|0.00",
        ];
        for row in cases {
            let (raw, want) = row.split_once('=').unwrap_or(("", ""));
            let p: Vec<&str> = raw.split(',').collect();
            let opt = |i: usize| p.get(i).filter(|s| !s.is_empty()).map(|s| (*s).to_owned());
            let req = |i: usize| p.get(i).copied().unwrap_or_default().to_owned();
            let input = TerminationInput {
                gross_salary: req(0),
                admission_date: req(1),
                termination_date: req(2),
                termination_type: req(3),
                notice_mode: req(4),
                expired_vacation_periods: opt(5).and_then(|s| s.parse().ok()),
                fgts_balance: opt(6),
            };
            assert_eq!(
                calculate(&input).ok().as_ref().map(summary).as_deref(),
                Some(want),
                "{row}"
            );
        }
    }

    #[test]
    fn validates_inputs_and_rules() {
        let bad_cases = [
            ("terminationDate", "2024-01-15", "termination.R1"),
            ("grossSalary", "-1.00", "termination.R1"),
            ("grossSalary", "1.234", "termination.R1"),
            ("grossSalary", "01.00", "termination.R1"),
            ("admissionDate", "2025-02-29", "termination.R1"),
            ("terminationDate", "2025-02-29", "termination.R1"),
            ("terminationType", "unknown", "termination.R2"),
            ("noticeMode", "invalid", "termination.R2"),
            ("expiredVacationPeriods", "-1", "termination.R1"),
            ("fgtsBalance", "100.", "termination.R1"),
        ];
        for (field, val, rule) in bad_cases {
            let input = with_input(|i| match field {
                "terminationDate" => {
                    i.admission_date = "2026-06-15".to_owned();
                    i.termination_date = val.to_owned();
                }
                "grossSalary" => i.gross_salary = val.to_owned(),
                "admissionDate" => i.admission_date = val.to_owned(),
                "terminationType" => i.termination_type = val.to_owned(),
                "noticeMode" => i.notice_mode = val.to_owned(),
                "expiredVacationPeriods" => {
                    i.expired_vacation_periods = val.parse().ok();
                }
                _ => i.fgts_balance = Some(val.to_owned()),
            });
            let err = calculate(&input).err();
            assert_eq!(
                err.map(|e| (e.kind, e.rule, e.field)),
                Some((ErrorKind::InvalidArgument, rule, Some(field)))
            );
        }
    }
}
