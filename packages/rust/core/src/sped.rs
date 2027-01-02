//! Offline pre-submission structural checker for unsigned pipe-delimited SPED EFD-ICMS/IPI text
//! files (`sped.R1`-`R7`).
//!
//! ```
//! use brasil_interface::sped;
//! let sample = "|0000|018|0|01062026|30062026|EMPRESA|\n|9900|0000|1|\n|9900|9900|4|\n|9900|9990|1|\n|9900|9999|1|\n|9990|6|\n|9999|7|\n";
//! let res = sped::check_structure(sample).unwrap();
//! assert!(res.valid);
//! assert_eq!(res.line_count, 7);
//! ```

use std::collections::{BTreeMap, HashMap, HashSet};

use crate::error::invalid_input;
use crate::norm::{all_digits, trim};
use crate::{Error, calendar};

/// One structural issue found in an unsigned SPED EFD-ICMS/IPI file (`sped.R2`-`R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpedIssue {
    /// 1-based line number where the issue was found.
    pub line: usize,
    /// Register code on the line, or empty when framing failed.
    pub register: String,
    /// Stable machine-readable issue code.
    pub code: String,
    /// Human-readable description of the issue.
    pub message: String,
}

/// Result of [`check_structure`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpedCheckResult {
    /// `true` when no structural issues were found.
    pub valid: bool,
    /// Total number of lines in the file.
    pub line_count: usize,
    /// Structural issues collected across the file.
    pub issues: Vec<SpedIssue>,
}

struct ParsedLine<'a> {
    line_no: usize,
    register: &'a str,
    fields: Vec<&'a str>,
}

fn issue(line: usize, register: &str, code: &str, message: String) -> SpedIssue {
    SpedIssue {
        line,
        register: register.to_owned(),
        code: code.to_owned(),
        message,
    }
}

fn is_valid_register(s: &str) -> bool {
    s.len() == 4
        && s.bytes()
            .all(|b| b.is_ascii_digit() || b.is_ascii_uppercase())
}

fn is_date8(s: &str) -> bool {
    s.len() == 8 && all_digits(s)
}

fn parse_ddmmyyyy(s: &str) -> Option<i64> {
    let d = &s[0..2];
    let m = &s[2..4];
    let y = &s[4..8];
    calendar::parse(&format!("{y}-{m}-{d}"))
}

fn parse_count(s: &str) -> Option<usize> {
    (!s.is_empty() && all_digits(s))
        .then(|| s.parse().ok())
        .flatten()
}

fn check_row<'a>(
    row: &ParsedLine<'a>,
    counts: &BTreeMap<&str, usize>,
    block_counts: &HashMap<&str, usize>,
    seen_9900: &mut HashSet<&'a str>,
    line_count: usize,
    issues: &mut Vec<SpedIssue>,
) {
    match row.register {
        "0000" => {
            let dt_ini_raw = row.fields.get(3).copied().unwrap_or("");
            let dt_fin_raw = row.fields.get(4).copied().unwrap_or("");
            if is_date8(dt_ini_raw) && is_date8(dt_fin_raw) {
                match (parse_ddmmyyyy(dt_ini_raw), parse_ddmmyyyy(dt_fin_raw)) {
                    (Some(ini), Some(fin)) if ini > fin => issues.push(issue(
                        row.line_no,
                        "0000",
                        "invalid_date_range",
                        "DT_INI is after DT_FIN".to_owned(),
                    )),
                    (None, _) | (_, None) => issues.push(issue(
                        row.line_no,
                        "0000",
                        "invalid_date_range",
                        "invalid DT_INI or DT_FIN date".to_owned(),
                    )),
                    _ => {}
                }
            }
        }
        "9900" => {
            let target = row.fields.get(1).copied().unwrap_or("");
            let declared_raw = row.fields.get(2).copied().unwrap_or("");
            if !seen_9900.insert(target) {
                issues.push(issue(
                    row.line_no,
                    "9900",
                    "duplicate_register_count",
                    format!("duplicate 9900 count for register {target}"),
                ));
            }
            let actual = counts.get(target).copied().unwrap_or(0);
            if parse_count(declared_raw) != Some(actual) {
                issues.push(issue(
                    row.line_no,
                    "9900",
                    "register_count_mismatch",
                    format!(
                        "register {target} count mismatch: declared {declared_raw}, actual {actual}"
                    ),
                ));
            }
        }
        reg if reg.ends_with("990") => {
            let blk = &reg[..1];
            let actual = block_counts.get(blk).copied().unwrap_or(0);
            let declared_raw = row.fields.get(1).copied().unwrap_or("");
            if parse_count(declared_raw) != Some(actual) {
                let code = if reg == "9990" {
                    "block9_count_mismatch"
                } else {
                    "block_count_mismatch"
                };
                issues.push(issue(
                    row.line_no,
                    reg,
                    code,
                    format!("block {blk} count mismatch: declared {declared_raw}, actual {actual}"),
                ));
            }
        }
        "9999" => {
            let declared_raw = row.fields.get(1).copied().unwrap_or("");
            if parse_count(declared_raw) != Some(line_count) {
                issues.push(issue(
                    row.line_no,
                    "9999",
                    "line_count_mismatch",
                    format!("line count mismatch: declared {declared_raw}, actual {line_count}"),
                ));
            }
        }
        _ => {}
    }
}

/// Checks the envelope structure, block closers (`x990`), register counts (`9900`), and opening
/// dates (`0000`) of an unsigned pipe-delimited SPED EFD-ICMS/IPI file (`sped.R1`-`R7`).
///
/// # Errors
///
/// Returns `invalid_input` (`sped.R1`) when `value` is empty or contains only whitespace.
pub fn check_structure(value: &str) -> Result<SpedCheckResult, Error> {
    if trim(value).is_empty() {
        return Err(invalid_input("sped.checkStructure", "sped.R1"));
    }

    let normalized = value.replace("\r\n", "\n");
    let body = normalized.strip_suffix('\n').unwrap_or(&normalized);
    let lines: Vec<&str> = body.split('\n').collect();
    let line_count = lines.len();

    let mut issues = Vec::new();
    let mut counts: BTreeMap<&str, usize> = BTreeMap::new();
    let mut block_counts: HashMap<&str, usize> = HashMap::new();
    let mut parsed = Vec::with_capacity(line_count);

    for (i, raw) in lines.iter().enumerate() {
        let line_no = i + 1;
        let Some(inner) = raw.strip_prefix('|').and_then(|s| s.strip_suffix('|')) else {
            issues.push(issue(
                line_no,
                "",
                "bad_framing",
                "line must start and end with '|'".to_owned(),
            ));
            continue;
        };
        let fields: Vec<&str> = inner.split('|').collect();
        let reg = fields.first().copied().unwrap_or("");
        if !is_valid_register(reg) {
            issues.push(issue(
                line_no,
                reg,
                "bad_register",
                format!("invalid register code: {reg}"),
            ));
            continue;
        }
        *counts.entry(reg).or_insert(0) += 1;
        let blk = reg.get(..1).unwrap_or("");
        *block_counts.entry(blk).or_insert(0) += 1;
        parsed.push(ParsedLine {
            line_no,
            register: reg,
            fields,
        });
    }

    let first = parsed.first();
    if !first.is_some_and(|row| row.line_no == 1 && row.register == "0000") {
        issues.push(issue(
            1,
            first.map_or("", |row| row.register),
            "missing_opening",
            "first line must be register 0000".to_owned(),
        ));
    }
    let last = parsed.last();
    if !last.is_some_and(|row| row.line_no == line_count && row.register == "9999") {
        issues.push(issue(
            line_count,
            last.map_or("", |row| row.register),
            "missing_closing",
            "last line must be register 9999".to_owned(),
        ));
    }

    let mut seen_9900 = HashSet::new();
    let has_9900 = counts.get("9900").copied().unwrap_or(0) > 0;

    for row in &parsed {
        check_row(
            row,
            &counts,
            &block_counts,
            &mut seen_9900,
            line_count,
            &mut issues,
        );
    }

    if has_9900 {
        for &reg in counts.keys() {
            if !seen_9900.contains(reg) {
                issues.push(issue(
                    0,
                    reg,
                    "missing_register_count",
                    format!("missing 9900 count for register {reg}"),
                ));
            }
        }
    }

    Ok(SpedCheckResult {
        valid: issues.is_empty(),
        line_count,
        issues,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn valid_sample() -> &'static str {
        "|0000|018|0|01062026|30062026|EMPRESA EXEMPLO|\n\
         |9900|0000|1|\n\
         |9900|9900|4|\n\
         |9900|9990|1|\n\
         |9900|9999|1|\n\
         |9990|6|\n\
         |9999|7|\n"
    }

    #[test]
    fn valid_file_and_crlf() {
        let res = check_structure(valid_sample());
        assert_eq!(
            res,
            Ok(SpedCheckResult {
                valid: true,
                line_count: 7,
                issues: Vec::new(),
            })
        );

        let crlf = valid_sample().replace('\n', "\r\n");
        let crlf_no_tail = crlf.trim_end_matches("\r\n");
        assert_eq!(check_structure(&crlf), res);
        assert_eq!(check_structure(crlf_no_tail), res);
    }

    #[test]
    fn rejects_empty_and_whitespace() {
        for bad in ["", "   ", "\r\n\t "] {
            let err = check_structure(bad).unwrap_err();
            assert_eq!(err.kind.as_str(), "invalid_input");
            assert_eq!(err.rule, "sped.R1");
        }
    }

    #[test]
    fn reports_framing_register_and_envelope_issues() {
        let res = check_structure("0000|bad\n|ab|\n|").unwrap();
        assert!(!res.valid);
        assert_eq!(res.line_count, 3);
        let codes: Vec<&str> = res.issues.iter().map(|i| i.code.as_str()).collect();
        assert_eq!(
            codes,
            vec![
                "bad_framing",
                "bad_register",
                "bad_framing",
                "missing_opening",
                "missing_closing"
            ]
        );
        assert_eq!(res.issues.first().map(|i| i.line), Some(1));
        assert_eq!(res.issues.get(1).map(|i| i.register.as_str()), Some("ab"));
        assert_eq!(res.issues.get(2).map(|i| i.line), Some(3));
    }

    #[test]
    fn reports_invalid_and_reversed_dates_and_count_mismatches() {
        let invalid_date =
            "|0000|018|0|29022026|30062026|EMP|\n|9900|0000|abc|\n|9990|1|\n|9999|9|\n";
        let res = check_structure(invalid_date).unwrap();
        assert!(!res.valid);
        let codes: Vec<&str> = res.issues.iter().map(|i| i.code.as_str()).collect();
        assert_eq!(
            codes,
            vec![
                "invalid_date_range",
                "register_count_mismatch",
                "block9_count_mismatch",
                "line_count_mismatch",
                "missing_register_count",
                "missing_register_count",
                "missing_register_count",
            ]
        );
        assert_eq!(
            res.issues.first().map(|i| i.message.as_str()),
            Some("invalid DT_INI or DT_FIN date")
        );

        let reversed = "|0000|018|0|30062026|01062026|EMP|\n|9999|2|\n";
        let res2 = check_structure(reversed).unwrap();
        assert_eq!(res2.issues.len(), 1);
        assert_eq!(
            res2.issues.first().map(|i| i.message.as_str()),
            Some("DT_INI is after DT_FIN")
        );

        let leap = "|0000|018|0|29022024|01032024|EMP|\n|0001|0|\n|9999|3|\n";
        assert!(check_structure(leap).unwrap().valid);
    }

    #[test]
    fn reports_block_closers_and_duplicate_or_missing_9900() {
        let block_bad = "|0000|\n|0990|9|\n|C990|2|\n|9990|9|\n|9999|5|\n";
        let res = check_structure(block_bad).unwrap();
        let codes: Vec<(&str, &str)> = res
            .issues
            .iter()
            .map(|i| (i.register.as_str(), i.code.as_str()))
            .collect();
        assert_eq!(
            codes,
            vec![
                ("0990", "block_count_mismatch"),
                ("C990", "block_count_mismatch"),
                ("9990", "block9_count_mismatch"),
            ]
        );
        assert_eq!(
            res.issues.first().map(|i| i.message.as_str()),
            Some("block 0 count mismatch: declared 9, actual 2")
        );
        assert_eq!(
            res.issues.get(1).map(|i| i.message.as_str()),
            Some("block C count mismatch: declared 2, actual 1")
        );

        let dup_and_missing = "|0000|\n|9900|0000|1|\n|9900|0000|1|\n|9900|9900|3|\n|9999|5|\n";
        let res2 = check_structure(dup_and_missing).unwrap();
        let summary: Vec<(usize, &str, &str)> = res2
            .issues
            .iter()
            .map(|i| (i.line, i.register.as_str(), i.code.as_str()))
            .collect();
        assert_eq!(
            summary,
            vec![
                (3, "9900", "duplicate_register_count"),
                (0, "9999", "missing_register_count"),
            ]
        );
    }

    #[test]
    fn ignores_non_8_digit_dates_and_handles_edge_cases() {
        let partial = "|0000|018|0||30062026|EMP|\n|9999|2|\n";
        assert!(check_structure(partial).unwrap().valid);

        let zero_year = "|0000|018|0|01010000|02010000|EMP|\n|9999|2|\n";
        let res = check_structure(zero_year).unwrap();
        assert_eq!(
            res.issues.first().map(|i| i.code.as_str()),
            Some("invalid_date_range")
        );

        let missing_target = "|0000|\n|9900|C100|0|\n|9990|x|\n|9999|y|\n";
        let res2 = check_structure(missing_target).unwrap();
        let codes: Vec<(&str, &str)> = res2
            .issues
            .iter()
            .map(|i| (i.register.as_str(), i.code.as_str()))
            .collect();
        assert_eq!(
            codes,
            vec![
                ("9990", "block9_count_mismatch"),
                ("9999", "line_count_mismatch"),
                ("0000", "missing_register_count"),
                ("9900", "missing_register_count"),
                ("9990", "missing_register_count"),
                ("9999", "missing_register_count"),
            ]
        );
    }

    #[test]
    fn accepts_a_period_of_one_day() {
        let one_day = "|0000|018|0|01062026|01062026|EMP|\n|9999|2|\n";
        assert!(check_structure(one_day).unwrap().valid);
    }

    #[test]
    fn the_first_line_must_be_register_0000() {
        for (file, expected) in [
            ("|0001|0|\n|9999|2|\n", vec!["missing_opening"]),
            (
                "0000|\n|0000|\n|9999|3|\n",
                vec!["bad_framing", "missing_opening"],
            ),
        ] {
            let issues = check_structure(file).unwrap().issues;
            let codes: Vec<&str> = issues.iter().map(|i| i.code.as_str()).collect();
            assert_eq!(codes, expected, "{file}");
        }
    }
}
