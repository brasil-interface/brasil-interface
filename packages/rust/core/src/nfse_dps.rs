//! National NFS-e DPS 45-character identifier (`TSIdDPS`, valid for v1.01 and v1.02;
//! `nfseDps.R1`-`nfseDps.R3`).
//!
//! ```
//! use brasil_interface::nfse_dps::{self, NfseDpsIdInput};
//! let id = "DPS355030824730000500010100001000000000000001";
//! assert!(nfse_dps::is_valid_id(id));
//! let input = NfseDpsIdInput {
//!     municipality_code: "3550308".to_owned(),
//!     insc_type: "2".to_owned(),
//!     insc: "47300005000101".to_owned(),
//!     series: "1".to_owned(),
//!     number: "1".to_owned(),
//! };
//! assert_eq!(nfse_dps::build_id(&input).unwrap(), id);
//! ```

use crate::Error;
use crate::error::invalid_input;
use crate::norm::{self, Shape, all_digits};

/// Input fields for [`build_id`] (`nfseDps.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NfseDpsIdInput {
    /// 7-digit IBGE municipality code (`cMun`).
    pub municipality_code: String,
    /// `1` for CPF or `2` for CNPJ (`tpInsc`).
    pub insc_type: String,
    /// 11-digit CPF (without `000` prefix) or 14-char `[0-9A-Z]` CNPJ.
    pub insc: String,
    /// 1-5 digit DPS series (left-padded with zeros to 5).
    pub series: String,
    /// 1-15 digit DPS number (left-padded with zeros to 15).
    pub number: String,
}

/// Parsed fields of a valid NFS-e Nacional DPS identifier (`nfseDps.R2`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NfseDpsIdInfo {
    /// Positions 4-10: the IBGE municipality code (`cMun`).
    pub municipality_code: String,
    /// Position 11: `1` for CPF or `2` for CNPJ (`tpInsc`).
    pub insc_type: String,
    /// Positions 12-25: 11-digit CPF (without `000` prefix) or 14-char CNPJ.
    pub insc: String,
    /// Positions 26-30: the DPS series (5 digits).
    pub series: String,
    /// Positions 31-45: the DPS number (15 digits).
    pub number: String,
}

const SHAPE: Shape = Shape {
    separators: &[' '],
    alnum: true,
    lengths: &[45],
    rule: "nfseDps.R1",
    steps: None,
};

fn layout_ok(s: &str) -> bool {
    let insc_ok = match &s[10..11] {
        "1" => &s[11..14] == "000" && all_digits(&s[14..25]),
        "2" => true,
        _ => false,
    };
    s.starts_with("DPS") && all_digits(&s[3..10]) && insc_ok && all_digits(&s[25..45])
}

fn canonical(function: &'static str, value: &str) -> Result<String, Error> {
    let s = norm::canonical(function, value, &SHAPE)?;
    if layout_ok(&s) {
        Ok(s)
    } else {
        Err(invalid_input(function, "nfseDps.R1"))
    }
}

/// Whether `value` is a valid 45-character NFS-e Nacional DPS identifier (`nfseDps.R1`).
///
/// Never fails: any bad value gives `false`.
#[must_use]
pub fn is_valid_id(value: &str) -> bool {
    canonical("nfseDps.isValidId", value).is_ok()
}

/// Parses a valid 45-character DPS identifier into its fields (`nfseDps.R1`, `nfseDps.R2`).
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) when the value breaks `nfseDps.R1`.
pub fn parse_id(value: &str) -> Result<NfseDpsIdInfo, Error> {
    let s = canonical("nfseDps.parseId", value)?;
    let insc_type = &s[10..11];
    let insc = if insc_type == "1" {
        &s[14..25]
    } else {
        &s[11..25]
    };
    Ok(NfseDpsIdInfo {
        municipality_code: s[3..10].to_owned(),
        insc_type: insc_type.to_owned(),
        insc: insc.to_owned(),
        series: s[25..30].to_owned(),
        number: s[30..45].to_owned(),
    })
}

/// Builds a 45-character NFS-e Nacional DPS identifier from its fields (`nfseDps.R1`, `nfseDps.R3`).
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) when any field breaks `nfseDps.R3`.
pub fn build_id(fields: &NfseDpsIdInput) -> Result<String, Error> {
    let mun = norm::trim(&fields.municipality_code);
    let tp = norm::trim(&fields.insc_type);
    let doc = norm::trim(&fields.insc).to_ascii_uppercase();
    let ser = norm::trim(&fields.series);
    let num = norm::trim(&fields.number);

    if mun.len() != 7 || !all_digits(mun) {
        return Err(invalid_input("nfseDps.buildId", "nfseDps.R3"));
    }
    let padded_insc = match tp {
        "1" if doc.len() == 11 && all_digits(&doc) => format!("000{doc}"),
        "2" if doc.len() == 14
            && doc
                .bytes()
                .all(|b| b.is_ascii_digit() || b.is_ascii_uppercase()) =>
        {
            doc
        }
        _ => return Err(invalid_input("nfseDps.buildId", "nfseDps.R3")),
    };
    if !(1..=5).contains(&ser.len())
        || !all_digits(ser)
        || !(1..=15).contains(&num.len())
        || !all_digits(num)
    {
        return Err(invalid_input("nfseDps.buildId", "nfseDps.R3"));
    }
    Ok(format!("DPS{mun}{tp}{padded_insc}{ser:0>5}{num:0>15}"))
}

#[cfg(test)]
mod tests {
    use super::*;

    const CNPJ_ID: &str = "DPS355030824730000500010100001000000000000001";
    const CNPJ_ALNUM_ID: &str = "DPS3550308212ABC34501DE3500001000000000000001";
    const CPF_ID: &str = "DPS355030810001234567890900001000000000000001";

    #[test]
    fn validates_v101_and_v102_ids() {
        for v in [
            CNPJ_ID,
            CNPJ_ALNUM_ID,
            "dps3550308212abc34501de3500001000000000000001",
            CPF_ID,
            "DPS 3550308 247300005000101 00001 000000000000001",
        ] {
            assert!(is_valid_id(v), "{v}");
        }
        for v in [
            "DPS355030811111234567890900001000000000000001",
            "DPS35503081000A234567890900001000000000000001",
            "DPS355030834730000500010100001000000000000001",
            "NFS355030824730000500010100001000000000000001",
            "DPS355030A24730000500010100001000000000000001",
            "DPS35503082473000050001010000A000000000000001",
            "DPS35503082473000050001010000100000000000000",
            "",
        ] {
            assert!(!is_valid_id(v), "{v}");
        }
        assert!(!is_valid_id(&format!("{} {CNPJ_ID}", " ".repeat(220))));
    }

    #[test]
    fn parses_cnpj_and_cpf_ids() {
        assert_eq!(
            parse_id(CNPJ_ID).unwrap(),
            NfseDpsIdInfo {
                municipality_code: "3550308".to_owned(),
                insc_type: "2".to_owned(),
                insc: "47300005000101".to_owned(),
                series: "00001".to_owned(),
                number: "000000000000001".to_owned(),
            }
        );
        assert_eq!(
            parse_id("dps3550308212abc34501de3500001000000000000001")
                .unwrap()
                .insc,
            "12ABC34501DE35"
        );
        assert_eq!(
            parse_id(CPF_ID).unwrap(),
            NfseDpsIdInfo {
                municipality_code: "3550308".to_owned(),
                insc_type: "1".to_owned(),
                insc: "12345678909".to_owned(),
                series: "00001".to_owned(),
                number: "000000000000001".to_owned(),
            }
        );
        let err = parse_id("bad").unwrap_err();
        assert_eq!(err.kind.as_str(), "invalid_input");
        assert_eq!(err.rule, "nfseDps.R1");
    }

    fn id_input(
        municipality_code: &str,
        insc_type: &str,
        insc: &str,
        series: &str,
        number: &str,
    ) -> NfseDpsIdInput {
        NfseDpsIdInput {
            municipality_code: municipality_code.to_owned(),
            insc_type: insc_type.to_owned(),
            insc: insc.to_owned(),
            series: series.to_owned(),
            number: number.to_owned(),
        }
    }

    #[test]
    fn builds_and_rejects_bad_fields() {
        assert_eq!(
            build_id(&id_input("3550308", "2", "47300005000101", "1", "1")).unwrap(),
            CNPJ_ID
        );
        assert_eq!(
            build_id(&id_input(
                " 3550308 ",
                " 2 ",
                " 12abc34501de35 ",
                " 1 ",
                " 1 "
            ))
            .unwrap(),
            CNPJ_ALNUM_ID
        );
        assert_eq!(
            build_id(&id_input("3550308", "1", "12345678909", "1", "1")).unwrap(),
            CPF_ID
        );
        for args in [
            ("355030", "2", "47300005000101", "1", "1"),
            ("3550308", "3", "47300005000101", "1", "1"),
            ("3550308", "1", "1234567890", "1", "1"),
            ("3550308", "1", "1234567890A", "1", "1"),
            ("3550308", "2", "4730000500010", "1", "1"),
            ("3550308", "2", "4730000500010-", "1", "1"),
            ("3550308", "2", "47300005000101", "", "1"),
            ("3550308", "2", "47300005000101", "123456", "1"),
            ("3550308", "2", "47300005000101", "1", ""),
            ("3550308", "2", "47300005000101", "1", "1234567890123456"),
        ] {
            let err = build_id(&id_input(args.0, args.1, args.2, args.3, args.4)).unwrap_err();
            assert_eq!(err.kind.as_str(), "invalid_input");
            assert_eq!(err.rule, "nfseDps.R3");
        }
        // U+FEFF is not C-NORM-2 whitespace, so it must not be trimmed.
        let err = build_id(&id_input(
            "\u{feff}3550308",
            "2",
            "47300005000101",
            "1",
            "1",
        ))
        .unwrap_err();
        assert_eq!(err.kind.as_str(), "invalid_input");
        assert_eq!(err.rule, "nfseDps.R3");
    }
}
