//! CNES health facility types: 1 or 2 digits, left-zero-padded to 2 digits
//! (`cnesType.R1`-`cnesType.R4`).
//!
//! ```
//! use brasil_interface::cnes_type;
//! assert!(cnes_type::is_valid("1"));
//! assert_eq!(cnes_type::get(" 1 ").unwrap().description, "POSTO DE SAUDE");
//! assert_eq!(cnes_type::list().len(), 39);
//! ```

use crate::generated_cnes_type_cnes_type::CNES_TYPE_CNES_TYPE;
use crate::norm::{self, Shape};

const SHAPE: Shape = Shape {
    separators: &[],
    alnum: false,
    lengths: &[1, 2],
    rule: "cnesType.R1",
    steps: None,
};

/// Result of [`get`] and [`list`] (`cnesType.R2`-`cnesType.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CnesTypeInfo {
    /// The canonical 2-digit code.
    pub code: String,
    /// The verbatim `descricao_tipo_unidade` from the Ministério da Saúde Open Data API.
    pub description: String,
}

fn info(&(code, description): &(&str, &str)) -> CnesTypeInfo {
    CnesTypeInfo {
        code: code.to_owned(),
        description: description.to_owned(),
    }
}

/// Trim, check that 1 or 2 ASCII digits remain, and left-zero-pad 1-digit values (`cnesType.R1`).
fn canonical(value: &str) -> Option<String> {
    let code = norm::canonical("cnesType.get", value, &SHAPE).ok()?;
    if code.len() == 1 {
        Some(format!("0{code}"))
    } else {
        Some(code)
    }
}

/// Whether `value` is one of the 39 CNES facility type codes (`cnesType.R1`, `cnesType.R2`).
///
/// Never fails: any bad value gives `false`.
#[must_use]
pub fn is_valid(value: &str) -> bool {
    get(value).is_some()
}

/// The record of a code (`cnesType.R1`-`cnesType.R3`), or `None` when the value is not one of the
/// 39 codes, malformed values included (`C-NULL-1`). Never fails.
#[must_use]
pub fn get(value: &str) -> Option<CnesTypeInfo> {
    let code = canonical(value)?;
    CNES_TYPE_CNES_TYPE
        .iter()
        .find(|row| row.0 == code)
        .map(info)
}

/// All 39 CNES facility types, in ascending code order (`cnesType.R2`, `cnesType.R4`).
#[must_use]
pub fn list() -> Vec<CnesTypeInfo> {
    CNES_TYPE_CNES_TYPE.iter().map(info).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn checks_the_table() {
        for v in ["01", "02", "22", "73", "85", "1", "2", "4", "5", "7"] {
            assert!(is_valid(v), "{v}");
        }
        for v in [" 01 ", "\n73\n", " 1 "] {
            assert!(is_valid(v), "{v}");
        }
        assert!(is_valid(&format!("01{}", " ".repeat(254))));
        assert!(is_valid(&format!("1{}", " ".repeat(255))));
        for v in [
            "00", "03", "06", "99", "0", "3", "6", "9", "", "   ", "001", "0 1", "1a", "A1", "01.",
            "０１", "٠١", "１",
        ] {
            assert!(!is_valid(v), "{v}");
        }
        assert!(!is_valid(&format!("01{}", " ".repeat(255))));
        assert!(!is_valid(&format!("01{}😀", " ".repeat(253))));
    }

    #[test]
    fn gets_the_record() {
        let info = get("01").unwrap();
        assert_eq!(info.code, "01");
        assert_eq!(info.description, "POSTO DE SAUDE");

        let padded = get(" 5 ").unwrap();
        assert_eq!(padded.code, "05");
        assert_eq!(padded.description, "HOSPITAL GERAL");

        assert_eq!(get("7").unwrap().code, "07");
        assert_eq!(get("85").unwrap().description, "CENTRO DE IMUNIZACAO");

        for bad in ["00", "03", "99", "3", "001", "0 1", "", "   ", "０１"] {
            assert!(get(bad).is_none(), "{bad}");
        }
        assert!(get(&format!("01{}", " ".repeat(255))).is_none());
    }

    #[test]
    fn lists_all_39_in_ascending_code_order() {
        let all = list();
        assert_eq!(all.len(), 39);
        assert!(all.windows(2).all(|w| w[0].code < w[1].code));
        assert_eq!(all[0].code, "01");
        assert_eq!(all[0].description, "POSTO DE SAUDE");
        assert_eq!(all[38].code, "85");
        assert_eq!(all[38].description, "CENTRO DE IMUNIZACAO");
    }
}
