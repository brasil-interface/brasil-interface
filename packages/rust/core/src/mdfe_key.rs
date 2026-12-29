//! MDF-e access key, 44 characters: 43 positions and a check digit. The model is 58
//! (`mdfeKey.R1`-`mdfeKey.R17`).
//!
//! ```
//! use brasil_interface::mdfe_key;
//! let key = "35260747300005000101580010000000011000000014";
//! assert!(mdfe_key::is_valid(key));
//! assert_eq!(
//!     mdfe_key::format(key).unwrap(),
//!     "3526 0747 3000 0500 0101 5800 1000 0000 0110 0000 0014"
//! );
//! ```

use crate::Error;
use crate::explain::{Outcome, Recorder};
use crate::transport_key::{self, KeyInfo, Kind};

const KIND: Kind = Kind {
    rules: &[
        "mdfeKey.R1",
        "mdfeKey.R2",
        "mdfeKey.R3",
        "mdfeKey.R4",
        "mdfeKey.R5",
        "mdfeKey.R6",
        "mdfeKey.R7",
        "mdfeKey.R8",
        "mdfeKey.R9",
        "mdfeKey.R10",
        "mdfeKey.R11",
        "mdfeKey.R12",
        "mdfeKey.R13",
        "mdfeKey.R14",
        "mdfeKey.R15",
        "mdfeKey.R16",
        "mdfeKey.R17",
    ],
    models: &[("58", "123")],
    first_year: 2012,
};

/// Result of [`get_info`] (`mdfeKey.R7`, `mdfeKey.R8`).
pub type MdfeKeyInfo = KeyInfo;

/// The fields [`build`] takes, all text (`mdfeKey.R11`). The model is always 58, so there is none.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MdfeKeyInput {
    /// The IBGE code of the UF of the issuer, such as `35` (`mdfeKey.R12`).
    pub uf: String,
    /// The month of issue, `YYYY-MM`, from 2012 (`mdfeKey.R13`).
    pub year_month: String,
    /// A valid CNPJ or CPF, masked or not (`mdfeKey.R14`).
    pub issuer: String,
    /// One to three digits (`mdfeKey.R15`).
    pub series: String,
    /// One to nine digits, not zero (`mdfeKey.R15`).
    pub number: String,
    /// The type of emission: `1`, `2` or `3` (`mdfeKey.R16`).
    pub emission_type: String,
    /// The eight digits the issuer drew (`mdfeKey.R17`).
    pub numeric_code: String,
}

/// Whether `value` is an MDF-e access key: 44 characters after normalisation, the layout of R4, a
/// model of R5 and the check digit of R6 right.
///
/// Never fails: any bad value gives `false`.
#[must_use]
pub fn is_valid(value: &str) -> bool {
    transport_key::is_valid(&KIND, "mdfeKey.isValid", value)
}

/// Groups the 44 characters in fours, separated by spaces (`mdfeKey.R9`). Checks the shape only.
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) when the value breaks R1 to R5.
pub fn format(value: &str) -> Result<String, Error> {
    transport_key::format(&KIND, "mdfeKey.format", value)
}

/// The 44-character canonical form (`mdfeKey.R10`). Checks the shape only.
///
/// # Errors
///
/// As [`format()`].
pub fn parse(value: &str) -> Result<String, Error> {
    transport_key::parse(&KIND, "mdfeKey.parse", value)
}

/// The fields of a valid MDF-e access key (`mdfeKey.R6`, `mdfeKey.R7`).
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) for a bad shape,
/// [`ErrorKind::InvalidCheckDigit`](crate::ErrorKind::InvalidCheckDigit) when the check digit is wrong.
pub fn get_info(value: &str) -> Result<MdfeKeyInfo, Error> {
    transport_key::get_info(&KIND, "mdfeKey.getInfo", value)
}

/// Builds an MDF-e access key from its fields and computes the check digit (`mdfeKey.R11`).
///
/// # Errors
///
/// [`ErrorKind::InvalidArgument`](crate::ErrorKind::InvalidArgument) for the first field that breaks
/// its rule, named by its spec name in [`Error::field`](crate::Error::field).
pub fn build(fields: &MdfeKeyInput) -> Result<String, Error> {
    transport_key::build(
        &KIND,
        "mdfeKey.build",
        [
            ("uf", fields.uf.as_str()),
            ("yearMonth", fields.year_month.as_str()),
            ("issuer", fields.issuer.as_str()),
            ("model", "58"),
            ("series", fields.series.as_str()),
            ("number", fields.number.as_str()),
            ("emissionType", fields.emission_type.as_str()),
            ("numericCode", fields.numeric_code.as_str()),
        ],
    )
}

/// The steps of `isValid`, for `brasili explain`.
pub(crate) fn explain(value: &str, t: &mut Recorder) -> Outcome {
    transport_key::explain(&KIND, "mdfeKey.explain", value, t)
}
