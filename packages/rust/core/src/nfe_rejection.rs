//! NF-e and NFC-e SEFAZ status and rejection codes (`cStat`): 3 or 4 digits (`nfeRejection.R1`-`nfeRejection.R3`).
//!
//! ```
//! use brasil_interface::nfe_rejection;
//! assert!(nfe_rejection::is_valid(" 2 04 "));
//! assert_eq!(nfe_rejection::get("100").unwrap().category, "processing");
//! ```

use crate::generated_nfe_rejection_nfe_rejection::NFE_REJECTION_NFE_REJECTION;
use crate::norm::{self, Shape};

const SHAPE: Shape = Shape {
    separators: &[' '],
    alnum: false,
    lengths: &[3, 4],
    rule: "nfeRejection.R1",
    steps: None,
};

/// Result of [`get`] (`nfeRejection.R2`, `nfeRejection.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NfeRejectionInfo {
    /// The three- or four-digit `cStat` code.
    pub code: String,
    /// The category (`processing`, `rejected`, or `denied`).
    pub category: String,
    /// The official description from MOC 7.0 Anexo I or an in-force NT.
    pub message: String,
    /// Fix guidance derived from the official MOC 7.0 rule, or `None` when absent.
    pub fix: Option<String>,
}

/// Trim, drop the spaces, then check that three or four ASCII digits remain (`nfeRejection.R1`).
fn canonical(value: &str) -> Option<String> {
    norm::canonical("nfeRejection.get", value, &SHAPE).ok()
}

/// Whether `value` is one of the 1,113 codes in the bundled table, after the shape check
/// (`nfeRejection.R2`).
///
/// `false` can also mean a newer SEFAZ code not yet in the bundled table. Never fails: any bad
/// value gives `false`.
#[must_use]
pub fn is_valid(value: &str) -> bool {
    get(value).is_some()
}

/// The record of a code (`nfeRejection.R2`, `nfeRejection.R3`), or `None` when the value is not in
/// the bundled table, malformed values included (`C-NULL-1`).
///
/// `None` can also mean a newer SEFAZ code not yet in the bundled table. Never fails.
#[must_use]
pub fn get(value: &str) -> Option<NfeRejectionInfo> {
    let code = canonical(value)?;
    NFE_REJECTION_NFE_REJECTION
        .iter()
        .find(|row| row.0 == code)
        .map(|&(code, category, message, fix)| NfeRejectionInfo {
            code: code.to_owned(),
            category: category.to_owned(),
            message: message.to_owned(),
            fix: fix.map(str::to_owned),
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn checks_the_table() {
        for v in ["100", "204", "301", "1000", "1368", " 204 ", "2 04"] {
            assert!(is_valid(v), "{v}");
        }
        for v in ["000", "20", "2040", "20400", "20A", "", "   ", "２０４"] {
            assert!(!is_valid(v), "{v}");
        }
        assert!(!is_valid(&"2".repeat(257)));
    }

    #[test]
    fn gets_the_record() {
        let info = get("100").unwrap();
        assert_eq!(info.code, "100");
        assert_eq!(info.category, "processing");
        assert_eq!(info.message, "Autorizado o uso da NF-e");
        assert_eq!(info.fix, None);
        let rejected = get(" 204 ").unwrap();
        assert_eq!(rejected.category, "rejected");
        assert_eq!(
            rejected.message,
            "Rejeição: Duplicidade de NF-e [nRec:999999999999999]"
        );
        assert_eq!(
            rejected.fix.as_deref(),
            Some(
                "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente."
            )
        );
        let denied = get("301").unwrap();
        assert_eq!(denied.category, "denied");
        assert_eq!(
            denied.message,
            "Uso Denegado: Irregularidade fiscal do emitente"
        );
        assert_eq!(
            denied.fix.as_deref(),
            Some(
                "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas."
            )
        );
        let nt = get("1000").unwrap();
        assert_eq!(nt.code, "1000");
        assert_eq!(nt.category, "rejected");
        assert_eq!(
            nt.message,
            "Município do fato gerador do IBS informado indevidamente"
        );
        assert_eq!(nt.fix, None);
        assert!(get("000").is_none());
        assert!(get("20A").is_none());
        assert!(get("").is_none());
        assert!(get(&"2".repeat(257)).is_none());
    }
}
