//! Finds the CPFs and CNPJs in a text and masks them (`documentScan.R1`-`R10`).
//!
//! ```
//! use brasil_interface::document_scan;
//! let found = document_scan::find("cpf 172.868.097-25").unwrap();
//! assert_eq!((found[0].start, found[0].end), (4, 18));
//! assert_eq!(document_scan::mask("cpf 172.868.097-25").unwrap(), "cpf ***.868.097-**");
//! ```

use crate::error::invalid_input;
use crate::{Error, cnpj, cpf};

/// The text's length cap, in code points (`documentScan.R1`).
const MAX_CODE_POINTS: usize = 1_000_000;
/// The mask of a CNPJ (`documentScan.R9`). No source gives a CNPJ mask, so the whole number is covered (DEC-403).
const CNPJ_MASK: &str = "**.***.***/****-**";

/// A CPF or CNPJ found in a text (`documentScan.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DocumentMatch {
    /// `cpf` or `cnpj`.
    pub r#type: &'static str,
    /// The canonical form: 11 digits, or 14 characters in upper case.
    pub value: String,
    /// Position of the first character, in code points, from zero.
    pub start: usize,
    /// Position right after the last character, in code points.
    pub end: usize,
}

/// A run of `len` bytes of `class`, after the printed separator `sep` when there is one.
type Group = (usize, fn(&u8) -> bool, Option<u8>);

/// A kind of candidate: its name, its shape (R2, R3), and its area's `parse` and `isValid`.
struct Area {
    name: &'static str,
    groups: &'static [Group],
    parse: fn(&str) -> Result<String, Error>,
    is_valid: fn(&str) -> bool,
}

const CNPJ: Area = Area {
    name: "cnpj",
    groups: &[
        (2, u8::is_ascii_alphanumeric, None),
        (3, u8::is_ascii_alphanumeric, Some(b'.')),
        (3, u8::is_ascii_alphanumeric, Some(b'.')),
        (4, u8::is_ascii_alphanumeric, Some(b'/')),
        (2, u8::is_ascii_digit, Some(b'-')),
    ],
    parse: cnpj::parse,
    is_valid: cnpj::is_valid,
};

const CPF: Area = Area {
    name: "cpf",
    groups: &[
        (3, u8::is_ascii_digit, None),
        (3, u8::is_ascii_digit, Some(b'.')),
        (3, u8::is_ascii_digit, Some(b'.')),
        (2, u8::is_ascii_digit, Some(b'-')),
    ],
    parse: cpf::parse,
    is_valid: cpf::is_valid,
};

/// The end of the candidate that starts at `at`, when every group and printed separator is there (R2, R3).
fn walk(bytes: &[u8], at: usize, groups: &[Group]) -> Option<usize> {
    let mut i = at;
    for &(len, class, sep) in groups {
        if sep.is_some_and(|s| bytes.get(i) == Some(&s)) {
            i += 1;
        }
        for _ in 0..len {
            if !bytes.get(i).is_some_and(|&b| class(&b)) {
                return None;
            }
            i += 1;
        }
    }
    Some(i)
}

/// The area and the end of the candidate that starts at `at`, the CNPJ shape first (R4, R6). No ASCII letter or digit
/// may come right before or right after it.
fn candidate_at(bytes: &[u8], at: usize) -> Option<(Area, usize)> {
    let before = at.checked_sub(1).and_then(|p| bytes.get(p));
    if before.is_some_and(u8::is_ascii_alphanumeric) {
        return None;
    }
    [CNPJ, CPF].into_iter().find_map(|area| {
        let end = walk(bytes, at, area.groups)?;
        (!bytes.get(end).is_some_and(u8::is_ascii_alphanumeric)).then_some((area, end))
    })
}

/// A valid candidate: its kind, its canonical value, and its byte range in the text.
struct Found {
    kind: &'static str,
    value: String,
    from: usize,
    to: usize,
}

/// The valid candidates of a text, left to right (R5, R6).
fn scan(function: &'static str, text: &str) -> Result<Vec<Found>, Error> {
    if text.chars().count() > MAX_CODE_POINTS {
        return Err(invalid_input(function, "documentScan.R1"));
    }
    let bytes = text.as_bytes();
    let mut found = Vec::new();
    let mut at = 0;
    while at < bytes.len() {
        let accepted = candidate_at(bytes, at).and_then(|(area, to)| {
            // A candidate is ASCII, so its byte range is its code point range.
            let raw = text.get(at..to).unwrap_or_default();
            let value = (area.parse)(raw)
                .ok()
                .filter(|v| (area.is_valid)(v) && v.bytes().any(|b| b != b'0'))?;
            Some(Found {
                kind: area.name,
                value,
                from: at,
                to,
            })
        });
        match accepted {
            Some(hit) => {
                at = hit.to;
                found.push(hit);
            }
            None => at += 1,
        }
    }
    Ok(found)
}

/// Lists the valid CPFs and CNPJs in a text, in text order, with their positions in code points (`documentScan.R7`).
///
/// A document written in another form, such as with spaces, is not found, and about 1 in 100 other 11-digit numbers
/// passes as a CPF.
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) for a text over 1,000,000 code points (`documentScan.R1`).
pub fn find(text: &str) -> Result<Vec<DocumentMatch>, Error> {
    let mut index = 0;
    let mut position = 0;
    Ok(scan("documentScan.find", text)?
        .into_iter()
        .map(|found| {
            let start = position
                + text
                    .get(index..found.from)
                    .unwrap_or_default()
                    .chars()
                    .count();
            index = found.to;
            position = start + (found.to - found.from);
            DocumentMatch {
                r#type: found.kind,
                value: found.value,
                start,
                end: position,
            }
        })
        .collect())
}

/// Returns the text with each valid CPF as `***.ddd.ddd-**` and each valid CNPJ as `**.***.***/****-**`. The rest does
/// not change (`documentScan.R8` to `R10`).
///
/// # Errors
///
/// As [`find`].
pub fn mask(text: &str) -> Result<String, Error> {
    let mut out = String::with_capacity(text.len());
    let mut index = 0;
    for found in scan("documentScan.mask", text)? {
        out.push_str(text.get(index..found.from).unwrap_or_default());
        out.push_str(&if found.kind == "cpf" {
            // The value is 11 digits, so the mask cannot fail.
            cpf::format_with(&found.value, cpf::FormatOptions { obfuscate: true })
                .unwrap_or_default()
        } else {
            CNPJ_MASK.to_owned()
        });
        index = found.to;
    }
    out.push_str(text.get(index..).unwrap_or_default());
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ErrorKind;

    const CPF_VALUE: &str = "17286809725";
    const CNPJ_TEXT: &str = "12.abc.345/01de-35";

    fn document(kind: &'static str, value: &str, start: usize, end: usize) -> DocumentMatch {
        DocumentMatch {
            r#type: kind,
            value: value.to_owned(),
            start,
            end,
        }
    }

    #[test]
    fn finds_each_document_with_its_position_in_code_points() {
        let found = find(&format!("😀 {CPF_VALUE}, 😀{CNPJ_TEXT}")).unwrap();
        assert_eq!(
            found,
            [
                document("cpf", CPF_VALUE, 2, 13),
                document("cnpj", "12ABC34501DE35", 16, 34)
            ]
        );
    }

    #[test]
    fn finds_the_spec_examples() {
        assert_eq!(
            find("cpf=17286809725&x=1").unwrap(),
            [document("cpf", CPF_VALUE, 4, 15)]
        );
        assert_eq!(
            find("CNPJ 47.300.005/0001-01.").unwrap(),
            [document("cnpj", "47300005000101", 5, 23)]
        );
        assert_eq!(
            find("/users/17286809725/").unwrap(),
            [document("cpf", CPF_VALUE, 7, 18)]
        );
        assert_eq!(
            find("172868097-25 47300005/0001-01").unwrap(),
            [
                document("cpf", CPF_VALUE, 0, 12),
                document("cnpj", "47300005000101", 13, 29)
            ]
        );
        assert_eq!(
            find("😀 ação 17286809725").unwrap(),
            [document("cpf", CPF_VALUE, 7, 18)]
        );
    }

    #[test]
    fn needs_the_shape_check_digits_and_no_letter_or_digit_around() {
        for text in [
            "172 868 097 25",
            "172868097251",
            "35260747300005000101550010000000011000000013",
            "172.868.097-26",
            "111.111.111-11 00000000000 00000000000000 00.000.000/0000-00",
            "",
        ] {
            assert!(find(text).unwrap().is_empty(), "{text}");
        }
    }

    #[test]
    fn masks_each_document_and_keeps_the_rest() {
        assert_eq!(
            mask(&format!("a {CPF_VALUE}\n{CNPJ_TEXT} b")).unwrap(),
            "a ***.868.097-**\n**.***.***/****-** b"
        );
        assert_eq!(
            mask("cpf 172.868.097-25, tel. 11 91234-5678").unwrap(),
            "cpf ***.868.097-**, tel. 11 91234-5678"
        );
        assert_eq!(
            mask("CNPJ 47.300.005/0001-01.").unwrap(),
            "CNPJ **.***.***/****-**."
        );
        assert_eq!(mask("").unwrap(), "");
    }

    #[test]
    fn leaves_the_masked_text_as_it_is() {
        let once = mask("***.868.097-** **.***.***/****-**").unwrap();
        assert_eq!(once, "***.868.097-** **.***.***/****-**");
        assert_eq!(mask(&once).unwrap(), once);
    }

    #[test]
    fn goes_on_from_the_next_position_after_a_refused_candidate() {
        assert_eq!(
            find(&format!("172.868.097-26.{CPF_VALUE}")).unwrap().len(),
            1
        );
        assert_eq!(find("00000000000000 111.111.111-11").unwrap(), []);
    }

    #[test]
    fn takes_1_000_000_code_points_and_refuses_one_more() {
        let tail = format!(" {CPF_VALUE}");
        let text = "😀".repeat(MAX_CODE_POINTS - tail.len()) + &tail;
        assert_eq!(
            find(&text).unwrap().last().map(|m| m.end),
            Some(MAX_CODE_POINTS)
        );
        let too_long = text + " ";
        let err = find(&too_long).unwrap_err();
        assert_eq!(
            (err.kind, err.function, err.rule),
            (
                ErrorKind::InvalidInput,
                "documentScan.find",
                "documentScan.R1"
            )
        );
        let err = mask(&too_long).unwrap_err();
        assert_eq!(
            (err.kind, err.function, err.rule),
            (
                ErrorKind::InvalidInput,
                "documentScan.mask",
                "documentScan.R1"
            )
        );
    }

    #[test]
    fn answers_fast_on_text_full_of_near_matches() {
        let start = std::time::Instant::now();
        assert_eq!(find(&"172.868.097-26.".repeat(60_000)).unwrap(), []);
        assert!(start.elapsed() < std::time::Duration::from_secs(5));
    }
}
