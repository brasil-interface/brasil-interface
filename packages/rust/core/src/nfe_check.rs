//! Pre-send NF-e field checker over already-read fields (`nfeCheck.R1`-`nfeCheck.R4`).
//!
//! ```
//! use brasil_interface::nfe_check::{self, NfeCheckInput};
//! assert_eq!(nfe_check::expected_total(10000, 500, 200, 1700).unwrap(), 11000);
//! assert!(nfe_check::check(&NfeCheckInput {
//!     access_key: "35260747300005000101550010000000011000000013".to_owned(),
//!     issuer_cnpj: "47.300.005/0001-01".to_owned(),
//!     recipient_document: String::new(),
//!     products_total_cents: 10000,
//!     discount_cents: 500,
//!     icms_deson_cents: 0,
//!     additions_cents: 500,
//!     invoice_total_cents: 10000,
//! }).is_empty());
//! ```

use crate::Error;
use crate::error::invalid_input;
use crate::{cfop, cnpj, cpf, csosn, cst, ncm, nfe_key};

/// Already-read header fields of an NF-e, for [`check`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NfeCheckInput {
    /// 44-digit NF-e access key.
    pub access_key: String,
    /// Issuer CNPJ (formatted or digits only).
    pub issuer_cnpj: String,
    /// Recipient CPF or CNPJ, or empty string when absent.
    pub recipient_document: String,
    /// Sum of product values (`vProd`) in cents.
    pub products_total_cents: i64,
    /// Total discount (`vDesc`) in cents.
    pub discount_cents: i64,
    /// Total desonerated ICMS (`vICMSDeson`) in cents.
    pub icms_deson_cents: i64,
    /// Additions (`vST + vFCPST + vFrete + vSeg + vOutro + vII + vIPI + vIPIDevol + vServ`) in cents.
    pub additions_cents: i64,
    /// Declared invoice total (`vNF`) in cents.
    pub invoice_total_cents: i64,
}

/// Already-read fields of one NF-e item, for [`check_item`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NfeCheckItemInput {
    /// 8-digit NCM code.
    pub ncm_code: String,
    /// 4-digit CFOP code.
    pub cfop_code: String,
    /// ICMS tax situation code (3-digit CST or CSOSN).
    pub tax_situation: String,
    /// Quantity (`qCom`) as non-negative ASCII decimal (`11v0-4`).
    pub quantity: String,
    /// Unit price (`vUnCom`) as non-negative ASCII decimal (`11v0-10`).
    pub unit_price: String,
    /// Declared item total (`vProd`) in cents.
    pub item_total_cents: i64,
}

/// Computes the expected NF-e total (`vNF`, MOC 7.0 Anexo I W16-10) in cents (`nfeCheck.R1`, `nfeCheck.R2`).
///
/// Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
/// NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
///
/// # Errors
///
/// [`ErrorKind::InvalidInput`](crate::ErrorKind::InvalidInput) with rule `nfeCheck.R1` when any amount is negative.
pub const fn expected_total(
    products_total_cents: i64,
    discount_cents: i64,
    icms_deson_cents: i64,
    additions_cents: i64,
) -> Result<i64, Error> {
    if products_total_cents < 0 || discount_cents < 0 || icms_deson_cents < 0 || additions_cents < 0
    {
        return Err(invalid_input("nfeCheck.expectedTotal", "nfeCheck.R1"));
    }
    Ok(products_total_cents - discount_cents - icms_deson_cents + additions_cents)
}

/// Checks access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (`nfeCheck.R3`).
///
/// Does not apply the three official W16-10 exceptions (direct billing of new vehicles, imports with CFOP 3xxx,
/// NT 2013/005 for `vICMSDeson`) or NT 2025.002's `W60` (`vNFTot` with IBS/CBS/IS).
#[must_use]
pub fn check(fields: &NfeCheckInput) -> Vec<String> {
    let mut issues = Vec::new();
    let key_valid = nfe_key::is_valid(&fields.access_key);
    if !key_valid {
        issues.push("invalid_access_key".to_owned());
    }
    let issuer_valid = cnpj::is_valid(&fields.issuer_cnpj);
    if !issuer_valid {
        issues.push("invalid_issuer_cnpj".to_owned());
    }
    if key_valid
        && issuer_valid
        && let (Ok(info), Ok(canonical_issuer)) = (
            nfe_key::get_info(&fields.access_key),
            cnpj::parse(&fields.issuer_cnpj),
        )
        && info.issuer != canonical_issuer
    {
        issues.push("issuer_key_mismatch".to_owned());
    }
    if !crate::norm::trim(&fields.recipient_document).is_empty()
        && !cpf::is_valid(&fields.recipient_document)
        && !cnpj::is_valid(&fields.recipient_document)
    {
        issues.push("invalid_recipient_document".to_owned());
    }
    if fields.products_total_cents < 0
        || fields.discount_cents < 0
        || fields.icms_deson_cents < 0
        || fields.additions_cents < 0
        || fields.invoice_total_cents < 0
    {
        issues.push("negative_amount".to_owned());
    } else {
        let expected =
            fields.products_total_cents - fields.discount_cents - fields.icms_deson_cents
                + fields.additions_cents;
        if fields.invoice_total_cents != expected {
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
pub fn check_item(fields: &NfeCheckItemInput) -> Vec<String> {
    let mut issues = Vec::new();
    if !ncm::is_valid(&fields.ncm_code) {
        issues.push("invalid_ncm".to_owned());
    }
    if !cfop::is_valid(&fields.cfop_code) {
        issues.push("invalid_cfop".to_owned());
    }
    if !cst::is_valid(&fields.tax_situation) && !csosn::is_valid(&fields.tax_situation) {
        issues.push("invalid_tax_situation".to_owned());
    }
    let q_scaled = parse_decimal_scaled(&fields.quantity, 11, 4);
    let u_scaled = parse_decimal_scaled(&fields.unit_price, 11, 10);
    if let (Some(q), Some(u)) = (q_scaled, u_scaled)
        && fields.item_total_cents >= 0
    {
        let expected_cents = round_half_even_div(q * u, ITEM_SCALE);
        let diff = expected_cents - i128::from(fields.item_total_cents);
        if !(-1..=1).contains(&diff) {
            issues.push("item_total_mismatch".to_owned());
        }
    } else {
        issues.push("invalid_amount".to_owned());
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

    const EMPTY: &[&str] = &[];

    fn base_check() -> NfeCheckInput {
        NfeCheckInput {
            access_key: KEY.to_owned(),
            issuer_cnpj: ISSUER.to_owned(),
            recipient_document: String::new(),
            products_total_cents: 10000,
            discount_cents: 0,
            icms_deson_cents: 0,
            additions_cents: 0,
            invoice_total_cents: 10000,
        }
    }

    fn item_input(
        ncm_code: &str,
        cfop_code: &str,
        tax_situation: &str,
        quantity: &str,
        unit_price: &str,
        item_total_cents: i64,
    ) -> NfeCheckItemInput {
        NfeCheckItemInput {
            ncm_code: ncm_code.to_owned(),
            cfop_code: cfop_code.to_owned(),
            tax_situation: tax_situation.to_owned(),
            quantity: quantity.to_owned(),
            unit_price: unit_price.to_owned(),
            item_total_cents,
        }
    }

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
        assert_eq!(
            check(&NfeCheckInput {
                discount_cents: 500,
                additions_cents: 500,
                ..base_check()
            }),
            EMPTY
        );
        assert_eq!(
            check(&NfeCheckInput {
                recipient_document: "   ".to_owned(),
                ..base_check()
            }),
            EMPTY
        );
        assert_eq!(
            check(&NfeCheckInput {
                recipient_document: "172.868.097-25".to_owned(),
                ..base_check()
            }),
            EMPTY
        );
        assert_eq!(
            check(&NfeCheckInput {
                recipient_document: OTHER_ISSUER.to_owned(),
                ..base_check()
            }),
            EMPTY
        );

        assert_eq!(
            check(&NfeCheckInput {
                access_key: BAD_KEY.to_owned(),
                issuer_cnpj: "47300005000102".to_owned(),
                recipient_document: "123".to_owned(),
                invoice_total_cents: 9999,
                ..base_check()
            }),
            vec![
                "invalid_access_key",
                "invalid_issuer_cnpj",
                "invalid_recipient_document",
                "total_mismatch",
            ]
        );
        assert_eq!(
            check(&NfeCheckInput {
                issuer_cnpj: OTHER_ISSUER.to_owned(),
                ..base_check()
            }),
            vec!["issuer_key_mismatch"]
        );
        assert_eq!(
            check(&NfeCheckInput {
                issuer_cnpj: "47300005000101".to_owned(),
                products_total_cents: -100,
                invoice_total_cents: -100,
                ..base_check()
            }),
            vec!["negative_amount"]
        );
        assert_eq!(
            check(&NfeCheckInput {
                invoice_total_cents: -1,
                ..base_check()
            }),
            vec!["negative_amount"]
        );
    }

    #[test]
    fn check_item_reports_issues_in_fixed_order() {
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "2.5", "10.00", 2500)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "102", "3", "0.3333", 100)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", " 2 ", "10.00", 2001)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "2", "10.00", 1999)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "1", "0.005", 0)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "1", "0.015", 2)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "1", "0.025", 2)),
            EMPTY
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "1", "0.005", 2)),
            vec!["item_total_mismatch"]
        );
        assert_eq!(
            check_item(&item_input(
                "01012100",
                "5102",
                "000",
                "1",
                "0.0250000001",
                1
            )),
            vec!["item_total_mismatch"]
        );
        assert_eq!(
            check_item(&item_input("01012100", "5102", "000", "2", "10.00", 2002)),
            vec!["item_total_mismatch"]
        );
        assert_eq!(
            check_item(&item_input("00000000", "9999", "99", "2", "10.00", 2500)),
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
                check_item(&item_input("01012100", "5102", "000", qty, price, total)),
                vec!["invalid_amount"],
                "expected invalid_amount for ({qty:?}, {price:?}, {total})"
            );
        }
        assert_eq!(
            check_item(&item_input(
                "01012100",
                "5102",
                "000",
                "99999999999.9999",
                "99999999999.9999999999",
                0
            )),
            vec!["item_total_mismatch"]
        );
    }
}
