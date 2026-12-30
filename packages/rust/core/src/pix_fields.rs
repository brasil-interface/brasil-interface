//! What the Pix functions share: text as JSON, amounts in hundredths, a choice from codes and the
//! document of a payer. Internal: `pix_charge`, `pix_payment` and `pix_automatic` use it.

use crate::error::invalid_argument;
use crate::pix_code::is_amount;
use crate::{Error, cnpj, cpf};

/// Text as JSON text. It has no control character, so only `"` and `\` need a backslash
/// (`pixCharge.R3`).
pub fn quote(text: &str) -> String {
    format!("\"{}\"", text.replace('\\', r"\\").replace('"', r#"\""#))
}

/// Hundredths as JSON text with two places, such as `"37.50"`.
pub fn money(hundredths: i64) -> String {
    format!("\"{}.{:02}\"", hundredths / 100, hundredths % 100)
}

/// An amount above zero in hundredths, such as `37.50` as 3750 (`pixCharge.R5`, and the values of
/// `pixCharge.R12` to `R15` under `rule`).
pub fn cents(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    text: &str,
) -> Result<i64, Error> {
    let value = is_amount(text).then(|| {
        let (whole, places) = text.split_once('.').unwrap_or((text, ""));
        format!("{whole}{places:0<2}")
            .parse::<i64>()
            .unwrap_or_default()
    });
    let message = "the amount must be above zero, with up to two places";
    value
        .filter(|&v| v > 0)
        .ok_or_else(|| invalid_argument(function, field, rule, message))
}

/// Text of `max` characters at most, and at least one, as JSON text. A control character breaks
/// `control`: `pixCharge.R2` for a charge, the rule of the field for the other functions.
pub fn text_field(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    control: &'static str,
    max: usize,
    value: &str,
) -> Result<String, Error> {
    if !(1..=max).contains(&value.chars().count()) {
        let message = "the text is empty or too long";
        return Err(invalid_argument(function, field, rule, message));
    }
    if value.chars().any(char::is_control) {
        let message = "the text has a control character";
        return Err(invalid_argument(function, field, control, message));
    }
    Ok(quote(value))
}

/// The `cpf` or `cnpj` member of the payer, without the mask, when the check digits are right. A
/// wrong id breaks `rule`.
pub fn document_member(
    function: &'static str,
    rule: &'static str,
    id: &str,
) -> Result<String, Error> {
    if cpf::is_valid(id) {
        cpf::parse(id).map(|document| format!("\"cpf\":\"{document}\""))
    } else if cnpj::is_valid(id) {
        cnpj::parse(id).map(|document| format!("\"cnpj\":\"{document}\""))
    } else {
        let message = "payerTaxId must be a CPF or CNPJ with valid check digits";
        Err(invalid_argument(function, "payerTaxId", rule, message))
    }
}

/// The text when it is one of `codes`, else an error of `rule`.
pub fn choice<'a>(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    codes: &[&str],
    text: &'a str,
) -> Result<&'a str, Error> {
    if codes.contains(&text) {
        Ok(text)
    } else {
        let message = "the value is not one of the codes of the rule";
        Err(invalid_argument(function, field, rule, message))
    }
}
