//! Monthly payroll calculations: employee INSS, withheld IRRF, and employer FGTS
//! (`payroll.R1`-`payroll.R7`).
//!
//! ```
//! use brasil_interface::payroll::{self, InssInput};
//! let res = payroll::calculate_inss(&InssInput {
//!     gross_salary: "6000.00".to_owned(),
//!     month: "2026-06".to_owned(),
//! })
//! .unwrap();
//! assert_eq!(res.contribution, "641.50");
//! ```

use crate::Error;
use crate::error::{invalid_argument, out_of_range};

/// Input for [`calculate_inss`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InssInput {
    /// Monthly gross salary as a non-negative decimal string with up to 2 decimal places.
    pub gross_salary: String,
    /// Reference month in `YYYY-MM` format.
    pub month: String,
}

/// Result of [`calculate_inss`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InssResult {
    /// Employee INSS contribution formatted with 2 decimal places.
    pub contribution: String,
    /// Salary capped at the period ceiling, formatted with 2 decimal places.
    pub contribution_base: String,
    /// Period INSS ceiling formatted with 2 decimal places.
    pub ceiling: String,
    /// Effective contribution rate as a percentage with 2 decimal places.
    pub effective_rate: String,
    /// Official legal act defining the table used.
    pub act: String,
}

/// Input for [`calculate_irpf`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IrpfInput {
    /// Monthly gross salary as a non-negative decimal string with up to 2 decimal places.
    pub gross_salary: String,
    /// Reference month in `YYYY-MM` format.
    pub month: String,
    /// Employee INSS contribution; computed automatically when `None`.
    pub inss: Option<String>,
    /// Number of dependents (non-negative integer).
    pub dependents: Option<i64>,
    /// Court-ordered alimony deduction.
    pub alimony: Option<String>,
    /// Other legal deductions.
    pub other_deductions: Option<String>,
}

/// Result of [`calculate_irpf`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IrpfResult {
    /// Final withheld IRRF tax after the monthly reduction.
    pub tax: String,
    /// Progressive IRRF tax before the Lei nº 15.270/2025 reduction.
    pub tax_before_reduction: String,
    /// Monthly tax reduction applied.
    pub reduction: String,
    /// Taxable base after deductions.
    pub taxable_base: String,
    /// Deduction amount applied (larger of legal deductions and simplified discount).
    pub deduction_used: String,
    /// Whether the monthly simplified discount was applied.
    pub used_simplified: bool,
    /// Official legal acts defining the table used.
    pub act: String,
}

/// Input for [`calculate_fgts`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FgtsInput {
    /// Monthly gross salary as a non-negative decimal string with up to 2 decimal places.
    pub gross_salary: String,
    /// Worker category: `"standard"` (default) or `"apprentice"`.
    pub category: Option<String>,
}

/// Result of [`calculate_fgts`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FgtsResult {
    /// Monthly employer FGTS deposit formatted with 2 decimal places.
    pub deposit: String,
    /// Applied percentage rate formatted with 2 decimal places.
    pub rate: String,
    /// Official legal act defining the rate.
    pub act: String,
}

/// Input for [`calculate_salary`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SalaryInput {
    /// Monthly gross salary as a non-negative decimal string with up to 2 decimal places.
    pub gross_salary: String,
    /// Reference month in `YYYY-MM` format.
    pub month: String,
    /// Number of dependents (non-negative integer).
    pub dependents: Option<i64>,
    /// Court-ordered alimony deduction.
    pub alimony: Option<String>,
    /// Other legal deductions.
    pub other_deductions: Option<String>,
    /// Worker FGTS category: `"standard"` (default) or `"apprentice"`.
    pub fgts_category: Option<String>,
}

/// Result of [`calculate_salary`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SalaryResult {
    /// Monthly gross salary formatted with 2 decimal places.
    pub gross_salary: String,
    /// Employee INSS contribution formatted with 2 decimal places.
    pub inss: String,
    /// Withheld IRRF tax formatted with 2 decimal places.
    pub irpf: String,
    /// Net salary (`gross_salary - inss - irpf`) formatted with 2 decimal places.
    pub net_salary: String,
    /// Employer FGTS deposit formatted with 2 decimal places.
    pub fgts: String,
}

struct InssTable {
    valid_from: &'static str,
    valid_until: &'static str,
    act: &'static str,
    ceiling: i128,
    // (lo, hi, rate_bps) where rate_bps is percentage * 100 (e.g. 7.5% = 750)
    brackets: &'static [(i128, i128, i128)],
}

struct IrpfTable {
    valid_from: &'static str,
    valid_until: &'static str,
    act: &'static str,
    dependent_deduction: i128,
    simplified_discount: i128,
    // (up_to, rate_bps, parcel_cents) where rate_bps is percentage * 100 (e.g. 27.5% = 2750)
    brackets: &'static [(Option<i128>, i128, i128)],
    reduction_zero_up_to: i128,
    reduction_max: i128,
    reduction_fade_up_to: i128,
    reduction_intercept: i128,
    reduction_slope_num: i128,
    reduction_slope_den: i128,
}

const INSS_2026_BRACKETS: &[(i128, i128, i128)] = &[
    (0, 162_100, 750),
    (162_100, 290_284, 900),
    (290_284, 435_427, 1_200),
    (435_427, 847_555, 1_400),
];

const INSS_TABLES: &[InssTable] = &[InssTable {
    valid_from: "2026-01",
    valid_until: "2026-12",
    act: "Portaria Interministerial MPS/MF nº 13/2026",
    ceiling: 847_555,
    brackets: INSS_2026_BRACKETS,
}];

const IRPF_2026_BRACKETS: &[(Option<i128>, i128, i128)] = &[
    (Some(242_880), 0, 0),
    (Some(282_665), 750, 18_216),
    (Some(375_105), 1_500, 39_416),
    (Some(466_468), 2_250, 67_549),
    (None, 2_750, 90_873),
];

const IRPF_TABLES: &[IrpfTable] = &[IrpfTable {
    valid_from: "2026-01",
    valid_until: "2026-12",
    act: "Lei nº 15.191/2025; Lei nº 15.270/2025",
    dependent_deduction: 18_959,
    simplified_discount: 60_720,
    brackets: IRPF_2026_BRACKETS,
    reduction_zero_up_to: 500_000,
    reduction_max: 31_289,
    reduction_fade_up_to: 735_000,
    reduction_intercept: 97_862,
    reduction_slope_num: 133_145,
    reduction_slope_den: 1_000_000,
}];

fn parse_cents(function: &'static str, field: &'static str, value: &str) -> Result<i128, Error> {
    let err = || {
        invalid_argument(
            function,
            field,
            "payroll.R1",
            "monetary amount must be a non-negative decimal with at most 2 decimal places",
        )
    };
    let (int_part, frac_part) = match value.split_once('.') {
        Some((i, f)) if matches!(f.len(), 1 | 2) && f.bytes().all(|b| b.is_ascii_digit()) => (i, f),
        Some(_) => return Err(err()),
        None => (value, ""),
    };
    let int_ok = int_part == "0"
        || (matches!(int_part.len(), 1..=15)
            && !int_part.starts_with('0')
            && int_part.bytes().all(|b| b.is_ascii_digit()));
    if !int_ok {
        return Err(err());
    }
    let whole: i128 = int_part.parse().unwrap_or(0);
    let mut frac_bytes = frac_part.bytes();
    let d1 = i128::from(frac_bytes.next().map_or(0, |b| b - b'0'));
    let d2 = i128::from(frac_bytes.next().map_or(0, |b| b - b'0'));
    Ok(whole * 100 + d1 * 10 + d2)
}

fn format_cents(cents: i128) -> String {
    let abs = cents.unsigned_abs();
    format!("{}.{:02}", abs / 100, abs % 100)
}

const fn div_half_up(num: i128, den: i128) -> i128 {
    (num + den / 2) / den
}

const fn parse_month<'a>(function: &'static str, value: &'a str) -> Result<&'a str, Error> {
    let valid = matches!(
        value.as_bytes(),
        [y1, y2, y3, y4, b'-', m1, m2]
            if y1.is_ascii_digit()
                && y2.is_ascii_digit()
                && y3.is_ascii_digit()
                && y4.is_ascii_digit()
                && matches!([*m1, *m2], [b'0', b'1'..=b'9'] | [b'1', b'0'..=b'2'])
    );
    if valid {
        Ok(value)
    } else {
        Err(invalid_argument(
            function,
            "month",
            "payroll.R2",
            "month must be in YYYY-MM format",
        ))
    }
}

fn find_inss_table(function: &'static str, month: &str) -> Result<&'static InssTable, Error> {
    INSS_TABLES
        .iter()
        .find(|t| month >= t.valid_from && month <= t.valid_until)
        .ok_or_else(|| out_of_range(function, "payroll.R3", "no official INSS table for month"))
}

fn find_irpf_table(function: &'static str, month: &str) -> Result<&'static IrpfTable, Error> {
    IRPF_TABLES
        .iter()
        .find(|t| month >= t.valid_from && month <= t.valid_until)
        .ok_or_else(|| out_of_range(function, "payroll.R3", "no official IRPF table for month"))
}

fn compute_inss_cents(gross_cents: i128, table: &InssTable) -> (i128, i128) {
    let base = gross_cents.min(table.ceiling);
    let mut total = 0;
    for &(lo, hi, rate_bps) in table.brackets {
        if base > lo {
            let slice = base.min(hi) - lo;
            total += (slice * rate_bps) / 10_000;
        }
    }
    (total, base)
}

/// Computes the progressive employee INSS contribution for a reference month (`payroll.R1`-`R4`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) when `gross_salary` or
/// `month` is malformed; [`ErrorKind::OutOfRange`](crate::ErrorKind::OutOfRange) when no official
/// table is in force for `month`.
pub fn calculate_inss(input: &InssInput) -> Result<InssResult, Error> {
    const FUNCTION: &str = "payroll.calculateInss";
    let gross = parse_cents(FUNCTION, "grossSalary", &input.gross_salary)?;
    let month = parse_month(FUNCTION, &input.month)?;
    let table = find_inss_table(FUNCTION, month)?;
    let (contribution, base) = compute_inss_cents(gross, table);
    let effective_rate = if gross == 0 {
        0
    } else {
        div_half_up(contribution * 10_000, gross)
    };
    Ok(InssResult {
        contribution: format_cents(contribution),
        contribution_base: format_cents(base),
        ceiling: format_cents(table.ceiling),
        effective_rate: format_cents(effective_rate),
        act: table.act.to_owned(),
    })
}

fn parse_optional_cents(
    function: &'static str,
    field: &'static str,
    value: Option<&str>,
) -> Result<i128, Error> {
    value.map_or(Ok(0), |raw| parse_cents(function, field, raw))
}

const fn parse_dependents(function: &'static str, value: Option<i64>) -> Result<i128, Error> {
    match value {
        None => Ok(0),
        Some(d) if d >= 0 => Ok(d as i128),
        Some(_) => Err(invalid_argument(
            function,
            "dependents",
            "payroll.R5",
            "dependents must be a non-negative integer",
        )),
    }
}

fn parse_fgts_rate(
    function: &'static str,
    field: &'static str,
    category: Option<&str>,
) -> Result<i128, Error> {
    match category {
        None | Some("standard") => Ok(8),
        Some("apprentice") => Ok(2),
        Some(_) => Err(invalid_argument(
            function,
            field,
            "payroll.R6",
            "category must be 'standard' or 'apprentice'",
        )),
    }
}

fn compute_irpf(
    gross: i128,
    inss_cents: i128,
    dependents: i128,
    alimony: i128,
    other_deductions: i128,
    table: &IrpfTable,
) -> (i128, IrpfResult) {
    let legal = inss_cents + dependents * table.dependent_deduction + alimony + other_deductions;
    let used_simplified = table.simplified_discount > legal;
    let deduction_used = if used_simplified {
        table.simplified_discount
    } else {
        legal
    };
    let taxable_base = (gross - deduction_used).max(0);
    let mut tax_before_reduction = 0;
    for &(up_to, rate_bps, parcel) in table.brackets {
        if up_to.is_none_or(|limit| taxable_base <= limit) {
            tax_before_reduction = (div_half_up(taxable_base * rate_bps, 10_000) - parcel).max(0);
            break;
        }
    }
    let reduction = if gross <= table.reduction_zero_up_to {
        tax_before_reduction.min(table.reduction_max)
    } else if gross <= table.reduction_fade_up_to {
        let intercept = table.reduction_intercept * table.reduction_slope_den;
        let slope = gross * table.reduction_slope_num;
        let raw = div_half_up((intercept - slope).max(0), table.reduction_slope_den);
        tax_before_reduction.min(raw)
    } else {
        0
    };
    let tax = tax_before_reduction - reduction;
    (
        tax,
        IrpfResult {
            tax: format_cents(tax),
            tax_before_reduction: format_cents(tax_before_reduction),
            reduction: format_cents(reduction),
            taxable_base: format_cents(taxable_base),
            deduction_used: format_cents(deduction_used),
            used_simplified,
            act: table.act.to_owned(),
        },
    )
}

/// Computes monthly withheld IRRF income tax, including automatic simplified discount and the
/// Lei nº 15.270/2025 reduction (`payroll.R1`-`R5`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) when any input field is
/// malformed; [`ErrorKind::OutOfRange`](crate::ErrorKind::OutOfRange) when no official table is in
/// force for `month`.
pub fn calculate_irpf(input: &IrpfInput) -> Result<IrpfResult, Error> {
    const FUNCTION: &str = "payroll.calculateIrpf";
    let gross = parse_cents(FUNCTION, "grossSalary", &input.gross_salary)?;
    let month = parse_month(FUNCTION, &input.month)?;
    let parsed_inss = input
        .inss
        .as_deref()
        .map(|raw| parse_cents(FUNCTION, "inss", raw))
        .transpose()?;
    let dependents = parse_dependents(FUNCTION, input.dependents)?;
    let alimony = parse_optional_cents(FUNCTION, "alimony", input.alimony.as_deref())?;
    let other = parse_optional_cents(
        FUNCTION,
        "otherDeductions",
        input.other_deductions.as_deref(),
    )?;
    let inss = match parsed_inss {
        Some(cents) => cents,
        None => compute_inss_cents(gross, find_inss_table(FUNCTION, month)?).0,
    };
    let table = find_irpf_table(FUNCTION, month)?;
    Ok(compute_irpf(gross, inss, dependents, alimony, other, table).1)
}

/// Computes the monthly employer FGTS deposit: 8% standard or 2% apprentice (`payroll.R1`, `R6`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) when `gross_salary` is
/// malformed or `category` is neither `"standard"` nor `"apprentice"`.
pub fn calculate_fgts(input: &FgtsInput) -> Result<FgtsResult, Error> {
    const FUNCTION: &str = "payroll.calculateFgts";
    let gross = parse_cents(FUNCTION, "grossSalary", &input.gross_salary)?;
    let rate_pct = parse_fgts_rate(FUNCTION, "category", input.category.as_deref())?;
    Ok(FgtsResult {
        deposit: format_cents((gross * rate_pct) / 100),
        rate: format_cents(rate_pct * 100),
        act: "Lei nº 8.036/1990, art. 15".to_owned(),
    })
}

/// Computes INSS, IRRF, net salary, and employer FGTS deposit for a monthly salary
/// (`payroll.R1`-`R7`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) when any input field is
/// malformed; [`ErrorKind::OutOfRange`](crate::ErrorKind::OutOfRange) when no official table is in
/// force for `month`.
pub fn calculate_salary(input: &SalaryInput) -> Result<SalaryResult, Error> {
    const FUNCTION: &str = "payroll.calculateSalary";
    let gross = parse_cents(FUNCTION, "grossSalary", &input.gross_salary)?;
    let month = parse_month(FUNCTION, &input.month)?;
    let dependents = parse_dependents(FUNCTION, input.dependents)?;
    let alimony = parse_optional_cents(FUNCTION, "alimony", input.alimony.as_deref())?;
    let other = parse_optional_cents(
        FUNCTION,
        "otherDeductions",
        input.other_deductions.as_deref(),
    )?;
    let fgts_rate = parse_fgts_rate(FUNCTION, "fgtsCategory", input.fgts_category.as_deref())?;
    let (Some(inss_table), Some(irpf_table)) = (
        INSS_TABLES
            .iter()
            .find(|t| month >= t.valid_from && month <= t.valid_until),
        IRPF_TABLES
            .iter()
            .find(|t| month >= t.valid_from && month <= t.valid_until),
    ) else {
        return Err(out_of_range(
            FUNCTION,
            "payroll.R3",
            "no official payroll table for month",
        ));
    };
    let (inss, _) = compute_inss_cents(gross, inss_table);
    let (irpf, _) = compute_irpf(gross, inss, dependents, alimony, other, irpf_table);
    Ok(SalaryResult {
        gross_salary: format_cents(gross),
        inss: format_cents(inss),
        irpf: format_cents(irpf),
        net_salary: format_cents(gross - inss - irpf),
        fgts: format_cents((gross * fgts_rate) / 100),
    })
}

#[cfg(test)]
mod tests;
