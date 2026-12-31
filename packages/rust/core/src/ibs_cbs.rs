//! Regular-regime CBS and IBS calculation per LC 214/2025 (`ibsCbs.R1`-`ibsCbs.R3`).
//!
//! Computes effective rates after reduction and tax amounts in cents with `HALF_EVEN` rounding
//! (ABNT NBR 5891, DEC-452).
//!
//! ```
//! use brasil_interface::ibs_cbs::{self, IbsCbsInput};
//! assert_eq!(ibs_cbs::effective_rate(9_000, 600_000).unwrap(), 3_600);
//! let res = ibs_cbs::calculate(&IbsCbsInput {
//!     base_cents: 100_000,
//!     cbs_rate: 88_000,
//!     ibs_uf_rate: 110_000,
//!     ibs_mun_rate: 67_000,
//!     reduction_rate: 600_000,
//! })
//! .unwrap();
//! assert_eq!(res.total_cents, 10_600);
//! ```

use crate::error::{self, Error};

const SCALE: i128 = 1_000_000;
const MAX_RATE: i64 = 1_000_000;
const RULE_R1: &str = "ibsCbs.R1";

/// Input fields for [`calculate`] (`ibsCbs.R1`-`ibsCbs.R3`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct IbsCbsInput {
    /// Tax base in cents (`>= 0`).
    pub base_cents: i64,
    /// Nominal CBS rate in 1/10000 of a percent (`0..=1_000_000`).
    pub cbs_rate: i64,
    /// Nominal state IBS rate in 1/10000 of a percent (`0..=1_000_000`).
    pub ibs_uf_rate: i64,
    /// Nominal municipal IBS rate in 1/10000 of a percent (`0..=1_000_000`).
    pub ibs_mun_rate: i64,
    /// Rate reduction in 1/10000 of a percent (`0..=1_000_000`).
    pub reduction_rate: i64,
}

/// Result of [`calculate`] (`ibsCbs.R3`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct IbsCbsResult {
    /// CBS amount in cents.
    pub cbs_cents: i64,
    /// State IBS amount in cents.
    pub ibs_uf_cents: i64,
    /// Municipal IBS amount in cents.
    pub ibs_mun_cents: i64,
    /// Sum of state and municipal IBS amounts in cents (`ibs_uf_cents + ibs_mun_cents`).
    pub ibs_total_cents: i64,
    /// Total tax amount in cents (`cbs_cents + ibs_total_cents`).
    pub total_cents: i64,
}

const fn is_valid_rate(value: i64) -> bool {
    value >= 0 && value <= MAX_RATE
}

/// Computes `roundHalfEven(a * b, 1_000_000)` for `a >= 0` and `0 <= b <= 1_000_000`.
/// Because `b <= SCALE`, the rounded quotient is always in `0..=a` and fits in `i64`.
fn mul_div_half_even(a: i64, b: i64) -> i64 {
    let product = i128::from(a) * i128::from(b);
    let mut q = product / SCALE;
    let r = product % SCALE;
    let twice = r * 2;
    if twice > SCALE || (twice == SCALE && q % 2 != 0) {
        q += 1;
    }
    i64::try_from(q).unwrap_or(a)
}

/// Computes the effective rate after reduction in 1/10000 of a percent with `HALF_EVEN` rounding
/// (`ibsCbs.R1`, `ibsCbs.R2`).
///
/// # Errors
///
/// Returns [`Error`] with kind [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) and rule
/// `ibsCbs.R1` when either rate is outside `0..=1_000_000`.
pub fn effective_rate(nominal_rate: i64, reduction_rate: i64) -> Result<i64, Error> {
    if !is_valid_rate(nominal_rate) || !is_valid_rate(reduction_rate) {
        return Err(error::invalid_input("ibsCbs.effectiveRate", RULE_R1));
    }
    Ok(mul_div_half_even(nominal_rate, MAX_RATE - reduction_rate))
}

/// Computes regular-regime CBS and IBS (UF and municipal) amounts in cents with `HALF_EVEN`
/// rounding (`ibsCbs.R1`-`ibsCbs.R3`).
///
/// # Errors
///
/// Returns [`Error`] with kind [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) and rule
/// `ibsCbs.R1` when `base_cents < 0` or any rate is outside `0..=1_000_000`.
pub fn calculate(fields: &IbsCbsInput) -> Result<IbsCbsResult, Error> {
    if fields.base_cents < 0
        || !is_valid_rate(fields.cbs_rate)
        || !is_valid_rate(fields.ibs_uf_rate)
        || !is_valid_rate(fields.ibs_mun_rate)
        || !is_valid_rate(fields.reduction_rate)
    {
        return Err(error::invalid_input("ibsCbs.calculate", RULE_R1));
    }

    let factor = MAX_RATE - fields.reduction_rate;
    let cbs_eff = mul_div_half_even(fields.cbs_rate, factor);
    let ibs_uf_eff = mul_div_half_even(fields.ibs_uf_rate, factor);
    let ibs_mun_eff = mul_div_half_even(fields.ibs_mun_rate, factor);

    let cbs_cents = mul_div_half_even(fields.base_cents, cbs_eff);
    let ibs_uf_cents = mul_div_half_even(fields.base_cents, ibs_uf_eff);
    let ibs_mun_cents = mul_div_half_even(fields.base_cents, ibs_mun_eff);
    let ibs_total_cents = ibs_uf_cents + ibs_mun_cents;
    let total_cents = cbs_cents + ibs_total_cents;

    Ok(IbsCbsResult {
        cbs_cents,
        ibs_uf_cents,
        ibs_mun_cents,
        ibs_total_cents,
        total_cents,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ErrorKind;

    #[test]
    fn effective_rate_rounds_half_even() {
        assert_eq!(effective_rate(9_000, 0), Ok(9_000));
        assert_eq!(effective_rate(9_000, 600_000), Ok(3_600));
        assert_eq!(effective_rate(3, 500_000), Ok(2));
        assert_eq!(effective_rate(5, 500_000), Ok(2));
        assert_eq!(effective_rate(1_000_000, 0), Ok(1_000_000));
        assert_eq!(effective_rate(1_000_000, 1_000_000), Ok(0));
        assert_eq!(effective_rate(0, 500_000), Ok(0));
        assert_eq!(effective_rate(3, 333_333), Ok(2));
        assert_eq!(effective_rate(2, 333_333), Ok(1));
    }

    #[test]
    fn effective_rate_rejects_out_of_range() {
        for (nominal, reduction) in [
            (-1, 0),
            (0, -1),
            (1_000_001, 0),
            (0, 1_000_001),
            (i64::MIN, 0),
            (0, i64::MAX),
        ] {
            let err = effective_rate(nominal, reduction).unwrap_err();
            assert_eq!(err.kind, ErrorKind::InvalidInput);
            assert_eq!(err.rule, "ibsCbs.R1");
            assert_eq!(err.function, "ibsCbs.effectiveRate");
        }
    }

    #[test]
    fn calculate_matches_spec_and_handles_large_bases() {
        assert_eq!(
            calculate(&IbsCbsInput {
                base_cents: 100_000,
                cbs_rate: 9_000,
                ibs_uf_rate: 1_000,
                ibs_mun_rate: 0,
                reduction_rate: 0,
            }),
            Ok(IbsCbsResult {
                cbs_cents: 900,
                ibs_uf_cents: 100,
                ibs_mun_cents: 0,
                ibs_total_cents: 100,
                total_cents: 1_000,
            })
        );
        assert_eq!(
            calculate(&IbsCbsInput {
                base_cents: 100_000,
                cbs_rate: 88_000,
                ibs_uf_rate: 110_000,
                ibs_mun_rate: 67_000,
                reduction_rate: 600_000,
            }),
            Ok(IbsCbsResult {
                cbs_cents: 3_520,
                ibs_uf_cents: 4_400,
                ibs_mun_cents: 2_680,
                ibs_total_cents: 7_080,
                total_cents: 10_600,
            })
        );
        assert_eq!(
            calculate(&IbsCbsInput {
                base_cents: 0,
                cbs_rate: 9_000,
                ibs_uf_rate: 1_000,
                ibs_mun_rate: 500,
                reduction_rate: 0,
            }),
            Ok(IbsCbsResult {
                cbs_cents: 0,
                ibs_uf_cents: 0,
                ibs_mun_cents: 0,
                ibs_total_cents: 0,
                total_cents: 0,
            })
        );
        let large = calculate(&IbsCbsInput {
            base_cents: i64::MAX / 4,
            cbs_rate: 1_000_000,
            ibs_uf_rate: 1_000_000,
            ibs_mun_rate: 0,
            reduction_rate: 0,
        })
        .unwrap();
        assert_eq!(large.cbs_cents, i64::MAX / 4);
        assert_eq!(large.ibs_total_cents, i64::MAX / 4);
        assert_eq!(large.total_cents, (i64::MAX / 4) * 2);
    }

    #[test]
    fn calculate_rejects_out_of_range() {
        for (base_cents, cbs_rate, ibs_uf_rate, ibs_mun_rate, reduction_rate) in [
            (-1, 9_000, 1_000, 0, 0),
            (100, -1, 0, 0, 0),
            (100, 1_000_001, 0, 0, 0),
            (100, 0, -1, 0, 0),
            (100, 0, 1_000_001, 0, 0),
            (100, 0, 0, -1, 0),
            (100, 0, 0, 1_000_001, 0),
            (100, 0, 0, 0, -1),
            (100, 0, 0, 0, 1_000_001),
        ] {
            let err = calculate(&IbsCbsInput {
                base_cents,
                cbs_rate,
                ibs_uf_rate,
                ibs_mun_rate,
                reduction_rate,
            })
            .unwrap_err();
            assert_eq!(err.kind, ErrorKind::InvalidInput);
            assert_eq!(err.rule, "ibsCbs.R1");
            assert_eq!(err.function, "ibsCbs.calculate");
        }
    }
}
