//! Courts by the `J.TR` code of the CNJ case number: 107 codes, with name and acronym (`court.R1`-`court.R7`).
//!
//! ```
//! use brasil_interface::court;
//! assert!(court::is_valid("8.26"));
//! assert_eq!(court::get("8.26").unwrap().acronym, "TJSP");
//! ```

use crate::generated_court_court::{COURT_COURT, CourtCourtRow};
use crate::norm::{self, Shape};

const SHAPE: Shape = Shape {
    separators: &['.', '-', ' '],
    alnum: false,
    lengths: &[3],
    rule: "court.R4",
    steps: None,
};

/// Result of [`get`] and [`list`] (`court.R6`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CourtInfo {
    /// The three digits of `J.TR`, with no separator, e.g. `826`.
    pub code: String,
    /// The branch of the judiciary, `J`: one digit.
    pub branch: String,
    /// The court inside the branch, `TR`: two digits.
    pub court: String,
    /// The acronym, e.g. `TJSP`. `TRE-SP` and `1ª CJM` are labels of this library (`court.R3`).
    pub acronym: String,
    /// The name in the CNJ directory of courts, or in Annex V for a military circuit (`court.R2`).
    pub name: String,
}

fn info(&(code, branch, court, acronym, name): &CourtCourtRow) -> CourtInfo {
    CourtInfo {
        code: code.to_owned(),
        branch: branch.to_owned(),
        court: court.to_owned(),
        acronym: acronym.to_owned(),
        name: name.to_owned(),
    }
}

/// Whether the value is one of the 107 court codes of the CNJ (`court.R5`). Never fails.
#[must_use]
pub fn is_valid(value: &str) -> bool {
    get(value).is_some()
}

/// The court of a `J.TR` code, or `None` when it is not one of the 107 codes (`court.R6`,
/// `C-NULL-1`). Never fails.
#[must_use]
pub fn get(value: &str) -> Option<CourtInfo> {
    let code = norm::canonical("court.get", value, &SHAPE).ok()?;
    COURT_COURT.iter().find(|row| row.0 == code).map(info)
}

/// The 107 courts and bodies, in ascending code order (`court.R7`).
#[must_use]
pub fn list() -> Vec<CourtInfo> {
    COURT_COURT.iter().map(info).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_a_code_with_any_separators() {
        for v in ["8.26", "826", "8-26", " 8 26 ", "8..26"] {
            assert!(is_valid(v), "{v}");
        }
        let found = get("8.26").unwrap();
        assert_eq!(
            (&*found.code, &*found.branch, &*found.court),
            ("826", "8", "26")
        );
        assert_eq!(found.acronym, "TJSP");
        assert_eq!(found.name, "Tribunal de Justiça de São Paulo");
    }

    #[test]
    fn follows_the_annex_order_of_the_states() {
        assert_eq!(get("6.25").unwrap().acronym, "TRE-SE");
        assert_eq!(get("6.26").unwrap().acronym, "TRE-SP");
    }

    #[test]
    fn has_nothing_for_other_codes_and_shapes() {
        for v in [
            "4.07",
            "6.90",
            "8.28",
            "9.14",
            "8/26",
            "82",
            "8260",
            "８２６",
            "",
        ] {
            assert!(get(v).is_none(), "{v}");
            assert!(!is_valid(v), "{v}");
        }
        assert!(is_valid(&format!("826{}", " ".repeat(253))));
        assert!(!is_valid(&format!("826{}", " ".repeat(254))));
    }

    #[test]
    fn lists_the_107_codes_in_order() {
        let all = list();
        assert_eq!(all.len(), 107);
        assert!(all.windows(2).all(|w| w[0].code < w[1].code));
    }
}
