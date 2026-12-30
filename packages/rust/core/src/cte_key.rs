//! CT-e access key, 44 characters: 43 positions and a check digit. The model is 57 (CT-e), 64 (GTV-e)
//! or 67 (CT-e OS) (`cteKey.R1`-`cteKey.R17`).
//!
//! ```
//! use brasil_interface::cte_key;
//! let key = "35260747300005000101570010000000011000000010";
//! assert!(cte_key::is_valid(key));
//! assert_eq!(
//!     cte_key::format(key).unwrap(),
//!     "3526 0747 3000 0500 0101 5700 1000 0000 0110 0000 0010"
//! );
//! ```

use crate::Error;
use crate::explain::{Outcome, Recorder};
use crate::transport_key::{self, KeyInfo, Kind};

const KIND: Kind = Kind {
    rules: &[
        "cteKey.R1",
        "cteKey.R2",
        "cteKey.R3",
        "cteKey.R4",
        "cteKey.R5",
        "cteKey.R6",
        "cteKey.R7",
        "cteKey.R8",
        "cteKey.R9",
        "cteKey.R10",
        "cteKey.R11",
        "cteKey.R12",
        "cteKey.R13",
        "cteKey.R14",
        "cteKey.R15",
        "cteKey.R16",
        "cteKey.R17",
    ],
    models: &[("57", "134578"), ("64", "1278"), ("67", "1578")],
    first_year: 2009,
};

/// Result of [`get_info`] (`cteKey.R7`, `cteKey.R8`).
pub type CteKeyInfo = KeyInfo;

/// The fields [`build`] takes, all text (`cteKey.R11`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CteKeyInput {
    /// The IBGE code of the UF of the issuer, such as `35` (`cteKey.R12`).
    pub uf: String,
    /// The month of issue, `YYYY-MM`, from 2009 (`cteKey.R13`).
    pub year_month: String,
    /// A valid CNPJ or CPF, masked or not (`cteKey.R14`).
    pub issuer: String,
    /// `57` (CT-e), `64` (GTV-e) or `67` (CT-e OS) (`cteKey.R5`).
    pub model: String,
    /// One to three digits (`cteKey.R15`).
    pub series: String,
    /// One to nine digits, not zero (`cteKey.R15`).
    pub number: String,
    /// The type of emission, one the model takes (`cteKey.R16`).
    pub emission_type: String,
    /// The eight digits the issuer drew (`cteKey.R17`).
    pub numeric_code: String,
}

/// Whether `value` is a CT-e access key: 44 characters after normalisation, the layout of R4, a
/// model of R5 and the check digit of R6 right.
///
/// Never fails: any bad value gives `false`.
#[must_use]
pub fn is_valid(value: &str) -> bool {
    transport_key::is_valid(&KIND, "cteKey.isValid", value)
}

/// Groups the 44 characters in fours, separated by spaces (`cteKey.R9`). Checks the shape only.
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) when the value breaks R1 to R5.
pub fn format(value: &str) -> Result<String, Error> {
    transport_key::format(&KIND, "cteKey.format", value)
}

/// The 44-character canonical form (`cteKey.R10`). Checks the shape only.
///
/// # Errors
///
/// As [`format()`].
pub fn parse(value: &str) -> Result<String, Error> {
    transport_key::parse(&KIND, "cteKey.parse", value)
}

/// The fields of a valid CT-e access key (`cteKey.R6`, `cteKey.R7`).
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) for a bad shape,
/// [`ErrorKind::InvalidCheckDigit`](crate::ErrorKind::InvalidCheckDigit) when the check digit is wrong.
pub fn get_info(value: &str) -> Result<CteKeyInfo, Error> {
    transport_key::get_info(&KIND, "cteKey.getInfo", value)
}

/// Builds a CT-e access key from its fields and computes the check digit (`cteKey.R11`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) for the first field that breaks
/// its rule, named by its spec name in [`Error::field`](crate::Error::field).
pub fn build(fields: &CteKeyInput) -> Result<String, Error> {
    transport_key::build(
        &KIND,
        "cteKey.build",
        [
            ("uf", fields.uf.as_str()),
            ("yearMonth", fields.year_month.as_str()),
            ("issuer", fields.issuer.as_str()),
            ("model", fields.model.as_str()),
            ("series", fields.series.as_str()),
            ("number", fields.number.as_str()),
            ("emissionType", fields.emission_type.as_str()),
            ("numericCode", fields.numeric_code.as_str()),
        ],
    )
}

/// The steps of `isValid`, for `brasili explain`.
pub(crate) fn explain(value: &str, t: &mut Recorder) -> Outcome {
    transport_key::explain(&KIND, "cteKey.explain", value, t)
}
