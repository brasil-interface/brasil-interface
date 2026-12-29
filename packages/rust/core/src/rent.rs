//! Rent adjusted by the accumulated change of a price index (`rent.R1`-`rent.R8`).
//!
//! The product of the monthly changes is exact. Rust has no big integers in the standard library,
//! so it is kept as little-endian limbs of base 10^4.
//!
//! ```
//! use brasil_interface::rent;
//! let adjusted = rent::adjust("1000.00", &["1"; 12]).unwrap();
//! assert_eq!(adjusted.amount, "1126.83");
//! assert_eq!(adjusted.factor, "1.12682503");
//! ```

use std::fmt::Write;

use crate::Error;
use crate::currency;
use crate::error::{invalid_argument, invalid_input, out_of_range};
use crate::norm::all_digits;

const FN: &str = "rent.adjust";
/// 100%, in the units of [`factor_of`]: 10^-10 percent.
const ONE: i64 = 1_000_000_000_000;
const BASE: u64 = 10_000;
const FACTOR_PLACES: usize = 8;
const MIN_MONTHS: usize = 12;
const MAX_MONTHS: usize = 600;

/// What [`adjust`] returns (`rent.R5`, `rent.R6`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RentAdjustment {
    /// The adjusted rent, with two places: `"1093.00"`.
    pub amount: String,
    /// The accumulated factor of the index, with eight places: `"1.09299949"`.
    pub factor: String,
}

/// The factor of one month, `1 + change / 100`, times 10^12, or `None` when `text` is not a change of
/// `rent.R2` or is -100% or less.
fn factor_of(text: &str) -> Option<u64> {
    let (sign, body) = text.strip_prefix('-').map_or((1, text), |rest| (-1, rest));
    let (whole, places) = body.split_once('.').unwrap_or((body, "0"));
    let shaped = (1..=3).contains(&whole.len()) && (1..=10).contains(&places.len());
    if !(shaped && all_digits(whole) && all_digits(places)) {
        return None;
    }
    let whole: i64 = whole.parse().unwrap_or_default();
    let places: i64 = format!("{places:0<10}").parse().unwrap_or_default();
    let factor = ONE + sign * (whole * 10_000_000_000 + places);
    (factor > 0).then_some(factor.unsigned_abs())
}

/// `limbs` times `factor`. A limb is below 10^4 and `factor` below 10^14, so nothing overflows.
fn times(limbs: &mut Vec<u64>, factor: u64) {
    let mut carry = 0;
    for limb in limbs.iter_mut() {
        let value = *limb * factor + carry;
        *limb = value % BASE;
        carry = value / BASE;
    }
    while carry > 0 {
        limbs.push(carry % BASE);
        carry /= BASE;
    }
}

/// `limbs` without its `count` lowest limbs, rounded half up by the highest one dropped.
fn drop_rounded(limbs: &[u64], count: usize) -> Vec<u64> {
    let mut kept = limbs.get(count..).unwrap_or_default().to_vec();
    let mut carry = u64::from(limbs.get(count - 1).is_some_and(|&limb| limb >= BASE / 2));
    for limb in &mut kept {
        if carry == 0 {
            break;
        }
        let value = *limb + carry;
        *limb = value % BASE;
        carry = value / BASE;
    }
    if carry > 0 {
        kept.push(carry);
    }
    kept
}

/// The number the limbs stand for, in decimal, without leading zeros.
fn decimal(limbs: &[u64]) -> String {
    let mut text = String::new();
    for limb in limbs.iter().rev() {
        let _ = write!(text, "{limb:04}");
    }
    let trimmed = text.trim_start_matches('0');
    if trimmed.is_empty() {
        "0".to_owned()
    } else {
        trimmed.to_owned()
    }
}

/// A whole number in decimal, written with `places` decimal places: `("109300", 2)` is `"1093.00"`.
fn with_places(digits: &str, places: usize) -> String {
    let padded = format!("{digits:0>width$}", width = places + 1);
    let (whole, fraction) = padded.split_at(padded.len() - places);
    format!("{whole}.{fraction}")
}

/// The rent adjusted by the accumulated change of a price index (`rent.R4`).
///
/// `amount` is the rent of today, like `"1500.00"`. `monthly_rates` lists the change of each month in
/// percent, like `"0.52"`, from 12 to 600 months; `bcbSgs.ipca` gives them for the IPCA. A fall of the
/// index lowers the rent: there is no floor (`rent.R7`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) for bad `monthly_rates`
/// (`rent.R2`, `rent.R3`), [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) for a bad
/// `amount` (`rent.R1`), and [`ErrorKind::OutOfRange`](crate::ErrorKind::OutOfRange) for a rent of one
/// trillion or more, today or adjusted (`rent.R8`).
pub fn adjust(amount: &str, monthly_rates: &[&str]) -> Result<RentAdjustment, Error> {
    let factors = monthly_rates
        .iter()
        .copied()
        .map(factor_of)
        .collect::<Option<Vec<u64>>>();
    let message = "monthlyRates must be a list like 0.52";
    let factors =
        factors.ok_or_else(|| invalid_argument(FN, "monthlyRates", "rent.R2", message))?;
    let months = factors.len();
    if !(MIN_MONTHS..=MAX_MONTHS).contains(&months) {
        let message = "monthlyRates must have 12 to 600 months";
        return Err(invalid_argument(FN, "monthlyRates", "rent.R3", message));
    }
    let (whole, cents) = currency::amount(FN, amount).map_err(|_| invalid_input(FN, "rent.R1"))?;
    let too_big = || out_of_range(FN, "rent.R8", "the rent is one trillion or more");
    let today = format!("{whole}{cents}")
        .parse::<u64>()
        .ok()
        .filter(|rent| *rent < 100_000_000_000_000)
        .ok_or_else(too_big)?;

    let mut product = vec![1];
    for factor in factors {
        times(&mut product, factor);
    }
    // The scale is 10^(12 * months), which is 10^(4 * (3 * months - 2)) times 10^8 (`rent.R5`).
    let factor = drop_rounded(&product, 3 * months - 2);
    let mut scaled = factor.clone();
    times(&mut scaled, today);
    // Two limbs are 10^8, which takes the factor back out (`rent.R6`). 15 digits is 10^14 or more.
    let centavos = decimal(&drop_rounded(&scaled, 2));
    if centavos.len() > 14 {
        return Err(too_big());
    }
    Ok(RentAdjustment {
        amount: with_places(&centavos, 2),
        factor: with_places(&decimal(&factor), FACTOR_PLACES),
    })
}

#[cfg(test)]
mod tests;
