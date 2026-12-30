//! Pre-send NF-e field checker over already-read fields (`nfeCheck.R1`-`nfeCheck.R4`).
//!
//! ```
//! use brasil_interface::nfe_check;
//! assert_eq!(nfe_check::expected_total(10000, 500, 200, 1700).unwrap(), 11000);
//! assert!(nfe_check::check(
//!     "35260747300005000101550010000000011000000013",
//!     "47.300.005/0001-01",
//!     "",
//!     10000,
//!     500,
//!     0,
//!     500,
//!     10000,
//! ).is_empty());
//! ```

use crate::Error;
use crate::error::invalid_input;
use crate::{cfop, cnpj, cpf, csosn, cst, ncm, nfe_key};

/// Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (`nfeCheck.R1`, `nfeCheck.R2`).
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) with rule `nfeCheck.R1` when any amount is negative.
pub fn expected_total(
    products_total_cents: i64,
    discount_cents: i64,
    icms_deson_cents: i64,
    additions_cents: i64,
) -> Result<i64, Error> {
    if products_total_cents < 0
        || discount_cents < 0
        || icms_deson_cents < 0
        || additions_cents < 0
    {
        return Err(invalid_input("nfeCheck.expectedTotal", "nfeCheck.R1"));
    }
    Ok(products_total_cents - discount_cents - icms_deson_cents + additions_cents)
}

/// Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (`nfeCheck.R3`).
#[must_use]
#[expect(clippy::too_many_arguments, reason = "matches spec signature nfeCheck.check")]
pub fn check(
    access_key: &str,
    issuer_cnpj: &str,
    recipient_document: &str,
    products_total_cents: i64,
    discount_cents: i64,
    icms_deson_cents: i64,
    additions_cents: i64,
    invoice_total_cents: i64,
) -> Vec<String> {
    let mut issues = Vec::new();
    let key_valid = nfe_key::is_valid(access_key);
    if !key_valid {
        issues.push("invalid_access_key".to_owned());
    }
    let issuer_valid = cnpj::is_valid(issuer_cnpj);
    if !issuer_valid {
        issues.push("invalid_issuer_cnpj".to_owned());
    }
    if key_valid
        && issuer_valid
        && let (Ok(info), Ok(canonical_issuer)) =
            (nfe_key::get_info(access_key), cnpj::parse(issuer_cnpj))
        && info.issuer != canonical_issuer
    {
        issues.push("issuer_key_mismatch".to_owned());
    }
    if !crate::norm::trim(recipient_document).is_empty()
        && !cpf::is_valid(recipient_document)
        && !cnpj::is_valid(recipient_document)
    {
        issues.push("invalid_recipient_document".to_owned());
    }
    if products_total_cents < 0
        || discount_cents < 0
        || icms_deson_cents < 0
        || additions_cents < 0
        || invoice_total_cents < 0
    {
        issues.push("negative_amount".to_owned());
    } else {
        let expected = products_total_cents - discount_cents - icms_deson_cents + additions_cents;
        if invoice_total_cents != expected {
            issues.push("total_mismatch".to_owned());
        }
    }
    issues
}

const ITEM_SCALE: i128 = 1_000_000_000_000; // 10^12 (10^4 * 10^10 / 10^2)

fn parse_decimal_scaled(value: &str, max_int: usize, max_frac: usize) -> Option<i128> {
    let s = crate::norm::trim(value);
    let (int_part, frac_part) = match s.split_once('.') {
        Some((i, f)) => {
            if f.is_empty() {
                return None;
            }
            (i, f)
        }
        None => (s, ""),
    };
    if int_part.is_empty() || int_part.len() > max_int || frac_part.len() > max_frac {
        return None;
    }
    if !crate::norm::all_digits(int_part) || !crate::norm::all_digits(frac_part) {
        return None;
    }
    let mut scaled: i128 = 0;
    for b in int_part.bytes().chain(frac_part.bytes()) {
        scaled = scaled * 10 + i128::from(b - b'0');
    }
    for _ in frac_part.len()..max_frac {
        scaled *= 10;
    }
    Some(scaled)
}

const fn round_half_even_div(numerator: i128, denom: i128) -> i128 {
    let mut q = numerator / denom;
    let r = numerator % denom;
    let twice = r * 2;
    if twice > denom || (twice == denom && q % 2 != 0) {
        q += 1;
    }
    q
}

/// Checks NCM, CFOP, CST/CSOSN, and item total (`qCom * vUnCom` vs `vProd` with R$ 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item (`nfeCheck.R4`).
#[must_use]
pub fn check_item(
    ncm_code: &str,
    cfop_code: &str,
    tax_situation: &str,
    quantity: &str,
    unit_price: &str,
    item_total_cents: i64,
) -> Vec<String> {
    let mut issues = Vec::new();
    if !ncm::is_valid(ncm_code) {
        issues.push("invalid_ncm".to_owned());
    }
    if !cfop::is_valid(cfop_code) {
        issues.push("invalid_cfop".to_owned());
    }
    if !cst::is_valid(tax_situation) && !csosn::is_valid(tax_situation) {
        issues.push("invalid_tax_situation".to_owned());
    }
    let q_scaled = parse_decimal_scaled(quantity, 11, 4);
    let u_scaled = parse_decimal_scaled(unit_price, 11, 10);
    if let (Some(q), Some(u)) = (q_scaled, u_scaled)
        && item_total_cents >= 0
    {
        let expected_cents = round_half_even_div(q * u, ITEM_SCALE);
        let diff = expected_cents - i128::from(item_total_cents);
        if !(-1..=1).contains(&diff) {
            issues.push("item_total_mismatch".to_owned());
        }
    } else {
        issues.push("negative_amount".to_owned());
    }
    issues
}

#[cfg(test)]
mod tests {
    use super::*;

    const KEY: &str = "35260747300005000101550010000000011000000013";
    const BAD_KEY: &str = "35260747300005000101550010000000011000000014";
    const ISSUER: &str = "47.300.005/0001-01";
    const OTHER_ISSUER: &str = "11.222.333/0001-81";

    #[test]
    fn expected_total_computes_w16_formula_and_rejects_negatives() {
        assert_eq!(expected_total(10000, 500, 200, 1700).unwrap(), 11000);
        assert_eq!(expected_total(0, 0, 0, 0).unwrap(), 0);
        for args in [(-1, 0, 0, 0), (0, -1, 0, 0), (0, 0, -1, 0), (0, 0, 0, -1)] {
            let err = expected_total(args.0, args.1, args.2, args.3).unwrap_err();
            assert_eq!(err.kind.as_str(), "invalid_input");
            assert_eq!(err.function, "nfeCheck.expectedTotal");
            assert_eq!(err.rule, "nfeCheck.R1");
        }
    }

    #[test]
    fn check_reports_issues_in_fixed_order() {
        assert!(check(KEY, ISSUER, "", 10000, 500, 0, 500, 10000).is_empty());
        assert!(check(KEY, ISSUER, "   ", 10000, 0, 0, 0, 10000).is_empty());
        assert!(check(KEY, ISSUER, "172.868.097-25", 10000, 0, 0, 0, 10000).is_empty());
        assert!(check(KEY, ISSUER, OTHER_ISSUER, 10000, 0, 0, 0, 10000).is_empty());

        assert_eq!(
            check(BAD_KEY, "47300005000102", "123", 10000, 0, 0, 0, 9999),
            vec![
                "invalid_access_key",
                "invalid_issuer_cnpj",
                "invalid_recipient_document",
                "total_mismatch",
            ]
        );
        assert_eq!(
            check(KEY, OTHER_ISSUER, "", 10000, 0, 0, 0, 10000),
            vec!["issuer_key_mismatch"]
        );
        assert_eq!(
            check(KEY, "47300005000101", "", -100, 0, 0, 0, -100),
            vec!["negative_amount"]
        );
        assert_eq!(
            check(KEY, ISSUER, "", 10000, 0, 0, 0, -1),
            vec!["negative_amount"]
        );
    }

    #[test]
    fn check_item_reports_issues_in_fixed_order() {
        assert!(check_item("01012100", "5102", "000", "2.5", "10.00", 2500).is_empty());
        assert!(check_item("01012100", "5102", "102", "3", "0.3333", 100).is_empty());
        assert!(check_item("01012100", "5102", "000", " 2 ", "10.00", 2001).is_empty());
        assert!(check_item("01012100", "5102", "000", "2", "10.00", 1999).is_empty());
        assert!(check_item("01012100", "5102", "000", "1", "0.005", 0).is_empty());
        assert!(check_item("01012100", "5102", "000", "1", "0.015", 2).is_empty());
        assert!(check_item("01012100", "5102", "000", "1", "0.025", 2).is_empty());
        assert_eq!(
            check_item("01012100", "5102", "000", "1", "0.005", 2),
            vec!["item_total_mismatch"]
        );
        assert_eq!(
            check_item("01012100", "5102", "000", "1", "0.0250000001", 1),
            vec!["item_total_mismatch"]
        );
        assert_eq!(
            check_item("01012100", "5102", "000", "2", "10.00", 2002),
            vec!["item_total_mismatch"]
        );
        assert_eq!(
            check_item("00000000", "9999", "99", "2", "10.00", 2500),
            vec![
                "invalid_ncm",
                "invalid_cfop",
                "invalid_tax_situation",
                "item_total_mismatch",
            ]
        );
        for (qty, price, total) in [
            ("-1", "10.00", 1000),
            ("1", "-10.00", 1000),
            ("1", "10.00", -1),
            ("1.", "10.00", 1000),
            (".5", "10.00", 500),
            ("1,5", "10.00", 1500),
            ("1.23456", "1.00", 123),
            ("1", "1.01234567890", 101),
            ("100000000000", "1.00", 100),
            ("\u{feff}1", "10.00", 1000),
        ] {
            assert_eq!(
                check_item("01012100", "5102", "000", qty, price, total),
                vec!["negative_amount"],
                "expected negative_amount for ({qty:?}, {price:?}, {total})"
            );
        }
        assert_eq!(
            check_item("01012100", "5102", "000", "99999999999.9999", "99999999999.9999999999", 0),
            vec!["item_total_mismatch"]
        );
    }
}
