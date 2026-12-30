//! MDF-e access key, 44 characters: 43 positions and a check digit. The model is 58
//! (`mdfeKey.R1`-`mdfeKey.R18`).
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
use crate::cnpj;
use crate::error::invalid_argument;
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
    /// One to three digits (`mdfeKey.R15`): 920 to 969 for a CPF, unless the emission type is 3, and
    /// never for a CNPJ (`mdfeKey.R18`).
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
    let key = transport_key::build(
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
    )?;
    if series_fits(cnpj::is_valid(&fields.issuer), &key) {
        return Ok(key);
    }
    Err(invalid_argument(
        "mdfeKey.build",
        "series",
        "mdfeKey.R18",
        "the series does not fit the issuer",
    ))
}

/// Whether the series of `key` is one of a company, or of a person: 920 to 969, or any in the
/// emission type 3 (`mdfeKey.R18`). The series has 3 digits, so the text compares as the number.
fn series_fits(company: bool, key: &str) -> bool {
    let reserved = ("920"..="969").contains(&&key[22..25]);
    if company {
        !reserved
    } else {
        reserved || &key[34..35] == "3"
    }
}

/// The steps of `isValid`, for `brasili explain`.
pub(crate) fn explain(value: &str, t: &mut Recorder) -> Outcome {
    transport_key::explain(&KIND, "mdfeKey.explain", value, t)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_series_fits_the_issuer() {
        let build_with = |issuer: &str, series: &str, emission_type: &str| {
            build(&MdfeKeyInput {
                uf: "35".into(),
                year_month: "2026-07".into(),
                issuer: issuer.into(),
                series: series.into(),
                number: "1".into(),
                emission_type: emission_type.into(),
                numeric_code: "00000001".into(),
            })
        };
        let (company, person) = ("47300005000101", "17286809725");
        for (issuer, series, emission_type) in [
            (person, "920", "1"),
            (person, "969", "1"),
            (person, "1", "3"),
            (company, "919", "1"),
            (company, "970", "1"),
        ] {
            assert!(build_with(issuer, series, emission_type).is_ok());
        }
        for (issuer, series, emission_type) in [
            (person, "1", "1"),
            (person, "919", "1"),
            (person, "970", "1"),
            (company, "920", "1"),
            (company, "969", "3"),
        ] {
            let error = build_with(issuer, series, emission_type).unwrap_err();
            assert_eq!((error.rule, error.field), ("mdfeKey.R18", Some("series")));
        }
    }
}
