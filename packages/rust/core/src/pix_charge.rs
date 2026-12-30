//! Pix charges: the JSON body that creates a charge in the Pix API (`pixCharge.R1`-`pixCharge.R19`).
//! The library checks the fields and writes the text by hand. It sends nothing.
//!
//! ```
//! use brasil_interface::pix_charge::{self, ImmediateChargeInput};
//! let body = pix_charge::build_immediate(&ImmediateChargeInput {
//!     receiver: "cobranca@example.com".to_owned(),
//!     amount: "37".to_owned(),
//!     ..Default::default()
//! })
//! .unwrap();
//! assert_eq!(
//!     body,
//!     r#"{"calendario":{"expiracao":86400},"valor":{"original":"37.00"},"chave":"cobranca@example.com"}"#
//! );
//! ```

use std::collections::HashSet;

use crate::Error;
use crate::calendar::{day, iso_date, parse};
use crate::date::business::Calendar;
use crate::error::{invalid_argument, invalid_input, out_of_range};
use crate::norm::{all_digits, bounded, trim};
use crate::pix_code::is_amount;
use crate::{cnpj, cpf, pix_key};

/// The last day of the calendar (C-SIG-10).
const LAST_DAY: i64 = day(9999, 12, 31);
/// The time to live of an immediate charge without `expiration`, one day (`pixCharge.R8`).
const ONE_DAY: i64 = 86_400;
/// The longest time to live, in seconds (`pixCharge.R8`).
const MAX_SECONDS: i64 = 2_147_483_647;
/// The validity of a charge with a due date without `validityDays` (`pixCharge.R11`).
const THIRTY_DAYS: i64 = 30;
/// 100 percent, in hundredths (`pixCharge.R14`, `R15`).
const HUNDRED: i64 = 10_000;

mod input;
pub use input::{DueChargeInput, GetLastPaymentDateOptions, ImmediateChargeInput};

/// A fine, interest, rebate or discount: its type code and its value in hundredths.
#[derive(Clone, Copy)]
struct Pair<'a> {
    kind: &'a str,
    value: i64,
}

/// Whether the value can be the txid of a charge: 26 to 35 letters and digits, with no separator
/// (`pixCharge.R1`). Never fails: any bad value gives `false`.
#[must_use]
pub fn is_valid_txid(value: &str) -> bool {
    bounded(value).is_some_and(|txid| {
        (26..=35).contains(&txid.len()) && txid.bytes().all(|b| b.is_ascii_alphanumeric())
    })
}

/// The JSON body of an immediate charge, for `PUT /cob/{txid}` or `POST /cob` of the Pix API
/// (`pixCharge.R3`). It sends nothing.
///
/// # Errors
///
/// `invalid_argument` for the first field that is wrong, in the order of [`ImmediateChargeInput`]
/// (`pixCharge.R2`-`R9`).
pub fn build_immediate(fields: &ImmediateChargeInput) -> Result<String, Error> {
    const FUNCTION: &str = "pixCharge.buildImmediate";
    let key = receiver(FUNCTION, &fields.receiver)?;
    let amount = cents(FUNCTION, "amount", "pixCharge.R5", &fields.amount)?;
    let payer = payer_of(
        FUNCTION,
        fields.payer_tax_id.as_deref(),
        fields.payer_name.as_deref(),
    )?;
    let seconds = expiration(FUNCTION, fields.expiration.as_deref())?;
    let end = closing(FUNCTION, &key, fields.message.as_deref())?;
    let original = money(amount);
    Ok(format!(
        r#"{{"calendario":{{"expiracao":{seconds}}}{payer},"valor":{{"original":{original}}}{end}"#
    ))
}

/// The JSON body of a charge with a due date, for `PUT /cobv/{txid}` of the Pix API (`pixCharge.R3`).
///
/// It sends nothing and has no clock: the PSP refuses a due date in the past. The errors are those of
/// [`build_immediate`], with the fields of a due charge and the rules of `pixCharge.R10`-`R15`.
///
/// # Errors
///
/// `invalid_argument` for the first field that is wrong, in the order of [`DueChargeInput`].
pub fn build_due(fields: &DueChargeInput) -> Result<String, Error> {
    const FUNCTION: &str = "pixCharge.buildDue";
    let key = receiver(FUNCTION, &fields.receiver)?;
    let amount = cents(FUNCTION, "amount", "pixCharge.R5", &fields.amount)?;
    let due = parse(&fields.due_date).ok_or_else(|| {
        let message = "dueDate must be a day that exists";
        invalid_argument(FUNCTION, "dueDate", "pixCharge.R10", message)
    })?;
    let document = document_member(FUNCTION, &fields.payer_tax_id)?;
    let name = text_field(
        FUNCTION,
        "payerName",
        "pixCharge.R7",
        200,
        &fields.payer_name,
    )?;
    let payer = payer_member(&document, &name);
    let days = validity_of(FUNCTION, fields.validity_days.as_deref())?;
    let fine = pair_of(
        FUNCTION,
        ("fineType", "fineValue"),
        "pixCharge.R12",
        "12",
        fields.fine_type.as_deref(),
        fields.fine_value.as_deref(),
    )?;
    let interest = pair_of(
        FUNCTION,
        ("interestType", "interestValue"),
        "pixCharge.R13",
        "12345678",
        fields.interest_type.as_deref(),
        fields.interest_value.as_deref(),
    )?;
    let rebate = pair_of(
        FUNCTION,
        ("rebateType", "rebateValue"),
        "pixCharge.R14",
        "12",
        fields.rebate_type.as_deref(),
        fields.rebate_value.as_deref(),
    )?;
    if rebate
        .as_ref()
        .is_some_and(|p| p.value >= bound(p, amount, "1"))
    {
        let message = "the rebate must be below the amount, or below 100 percent";
        return Err(invalid_argument(
            FUNCTION,
            "rebateValue",
            "pixCharge.R14",
            message,
        ));
    }
    let discount = pair_of(
        FUNCTION,
        ("discountType", "discountValue"),
        "pixCharge.R15",
        "123456",
        fields.discount_type.as_deref(),
        fields.discount_value.as_deref(),
    )?;
    if discount
        .as_ref()
        .is_some_and(|p| p.value >= bound(p, amount, "134"))
    {
        let message = "the discount must be below the amount, or below 100 percent";
        return Err(invalid_argument(
            FUNCTION,
            "discountValue",
            "pixCharge.R15",
            message,
        ));
    }
    let fixed = discount.as_ref().is_some_and(|p| "12".contains(p.kind));
    let until = fields.discount_date.as_deref();
    let bad_date = if fixed {
        until.and_then(parse).is_none_or(|day| day > due)
    } else {
        until.is_some()
    };
    if bad_date {
        let message = "discountDate is for types 1 and 2 only, and must not be after dueDate";
        return Err(invalid_argument(
            FUNCTION,
            "discountDate",
            "pixCharge.R15",
            message,
        ));
    }

    let values = values_of(amount, fine, interest, rebate, discount, until);
    let due_date = &fields.due_date;
    let start = format!(
        r#"{{"calendario":{{"dataDeVencimento":"{due_date}","validadeAposVencimento":{days}}}{payer}"#
    );
    let end = closing(FUNCTION, &key, fields.message.as_deref())?;
    Ok(format!(r#"{start},"valor":{{{values}}}{end}"#))
}

/// The last day a charge with a due date can be paid (`pixCharge.R16`).
///
/// A due date that is not a business day moves to the next one. `validity_days` calendar days are
/// counted from it, and if the last is not a business day, the next one that is counts.
/// `closed_days` lists the holidays of the payer's city, which the library does not know; pass
/// `&[]` for none.
///
/// # Errors
///
/// As [`get_last_payment_date_with`].
pub fn get_last_payment_date(
    due_date: &str,
    validity_days: i64,
    closed_days: &[&str],
) -> Result<String, Error> {
    get_last_payment_date_with(
        due_date,
        validity_days,
        closed_days,
        GetLastPaymentDateOptions::default(),
    )
}

/// [`get_last_payment_date`], with the options.
///
/// # Errors
///
/// `invalid_input` for a `due_date` that is not a real day (`pixCharge.R18`); `invalid_argument` for
/// a negative `validity_days` (`pixCharge.R18`), a `closed_days` item that is not a real day
/// (`pixCharge.R17`) or a UF that is not one of the 27 codes (C-NORM-9); `unsupported` for a UF whose
/// holidays are on hold (`pixCharge.R17`); `out_of_range` for a last day after 9999-12-31
/// (`pixCharge.R19`).
pub fn get_last_payment_date_with(
    due_date: &str,
    validity_days: i64,
    closed_days: &[&str],
    options: GetLastPaymentDateOptions,
) -> Result<String, Error> {
    const FUNCTION: &str = "pixCharge.getLastPaymentDate";
    let GetLastPaymentDateOptions { uf } = options;
    let mut calendar = Calendar::new(FUNCTION, "pixCharge.R17", uf.as_deref(), |_| Vec::new())?;
    if validity_days < 0 {
        let message = "validityDays must be 0 or more";
        return Err(invalid_argument(
            FUNCTION,
            "validityDays",
            "pixCharge.R18",
            message,
        ));
    }
    let closed = closed_days
        .iter()
        .copied()
        .map(parse)
        .collect::<Option<HashSet<i64>>>();
    let message = "closedDays must be a list of dates";
    let closed =
        closed.ok_or_else(|| invalid_argument(FUNCTION, "closedDays", "pixCharge.R17", message))?;
    let due = parse(due_date).ok_or_else(|| invalid_input(FUNCTION, "pixCharge.R18"))?;
    let first = next_open(&mut calendar, &closed, due);
    let last = next_open(&mut calendar, &closed, first.saturating_add(validity_days));
    if last > LAST_DAY {
        let message = "the last day is after 9999-12-31";
        return Err(out_of_range(FUNCTION, "pixCharge.R19", message));
    }
    Ok(iso_date(last).unwrap_or_default())
}

/// The first day from `from` that is a business day of the payer and not one of `closed`. The walk
/// stops at the day after 9999-12-31, which the caller refuses, so a far `from` answers at once.
fn next_open(calendar: &mut Calendar, closed: &HashSet<i64>, from: i64) -> i64 {
    (from..=LAST_DAY)
        .find(|&day| calendar.business(day) && !closed.contains(&day))
        .unwrap_or(LAST_DAY + 1)
}

/// The receiver's key as JSON text, when `pixKey.isValid` accepts it (`pixCharge.R4`).
fn receiver(function: &'static str, value: &str) -> Result<String, Error> {
    if pix_key::is_valid(value) {
        Ok(quote(trim(value)))
    } else {
        let message = "receiver must be a Pix key";
        Err(invalid_argument(
            function,
            "receiver",
            "pixCharge.R4",
            message,
        ))
    }
}

/// An amount above zero in hundredths, such as `37.50` as 3750 (`pixCharge.R5`, and the values of
/// `pixCharge.R12` to `R15` under `rule`).
fn cents(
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

/// Hundredths as JSON text with two places, such as `"37.50"`.
fn money(hundredths: i64) -> String {
    format!("\"{}.{:02}\"", hundredths / 100, hundredths % 100)
}

/// Text as JSON text. The text has no control character, so only `"` and `\` need a backslash
/// (`pixCharge.R3`).
fn quote(text: &str) -> String {
    format!("\"{}\"", text.replace('\\', r"\\").replace('"', r#"\""#))
}

/// Text of `max` characters at most, and at least one, with no control character (`pixCharge.R2`,
/// `R7`, `R9`), as JSON text.
fn text_field(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    max: usize,
    value: &str,
) -> Result<String, Error> {
    if !(1..=max).contains(&value.chars().count()) {
        let message = "the text is empty or too long";
        return Err(invalid_argument(function, field, rule, message));
    }
    if value.chars().any(char::is_control) {
        let message = "the text has a control character";
        return Err(invalid_argument(function, field, "pixCharge.R2", message));
    }
    Ok(quote(value))
}

/// The `cpf` or `cnpj` member of the payer, without the mask, when the check digits are right
/// (`pixCharge.R6`).
fn document_member(function: &'static str, id: &str) -> Result<String, Error> {
    if cpf::is_valid(id) {
        cpf::parse(id).map(|document| format!("\"cpf\":\"{document}\""))
    } else if cnpj::is_valid(id) {
        cnpj::parse(id).map(|document| format!("\"cnpj\":\"{document}\""))
    } else {
        let message = "payerTaxId must be a CPF or CNPJ with valid check digits";
        Err(invalid_argument(
            function,
            "payerTaxId",
            "pixCharge.R6",
            message,
        ))
    }
}

/// The `devedor` object, with the comma before it (`pixCharge.R6`, `R7`).
fn payer_member(document: &str, name: &str) -> String {
    format!(r#","devedor":{{{document},"nome":{name}}}"#)
}

/// The `devedor` object of an immediate charge, which may have no payer. The tax id is checked
/// before the name, and the two come together or not at all (`pixCharge.R6`, `R7`).
fn payer_of(
    function: &'static str,
    tax_id: Option<&str>,
    name: Option<&str>,
) -> Result<String, Error> {
    let document = tax_id.map(|id| document_member(function, id)).transpose()?;
    match (document, name) {
        (None, None) => Ok(String::new()),
        (Some(document), Some(name)) => {
            let name = text_field(function, "payerName", "pixCharge.R7", 200, name)?;
            Ok(payer_member(&document, &name))
        }
        _ => {
            let message = "payerName and payerTaxId come together";
            Err(invalid_argument(
                function,
                "payerName",
                "pixCharge.R7",
                message,
            ))
        }
    }
}

/// The validity after the due date, from `validityDays`: 0 to 9999 digits (`pixCharge.R11`).
fn validity_of(function: &'static str, value: Option<&str>) -> Result<i64, Error> {
    value.map_or(Ok(THIRTY_DAYS), |text| {
        digits(text, 4).ok_or_else(|| {
            let message = "validityDays must be 0 to 9999";
            invalid_argument(function, "validityDays", "pixCharge.R11", message)
        })
    })
}

/// The time to live in seconds, from `expiration`: 1 to 2147483647 (`pixCharge.R8`).
fn expiration(function: &'static str, value: Option<&str>) -> Result<i64, Error> {
    value.map_or(Ok(ONE_DAY), |text| {
        digits(text, 10)
            .filter(|seconds| (1..=MAX_SECONDS).contains(seconds))
            .ok_or_else(|| {
                let message = "expiration must be 1 to 2147483647 seconds";
                invalid_argument(function, "expiration", "pixCharge.R8", message)
            })
    })
}

/// The `valor` object without its braces: the amount, then each fine, interest, rebate and discount
/// given (`pixCharge.R12`-`R15`). A discount with a date is a fixed-date discount.
fn values_of(
    amount: i64,
    fine: Option<Pair>,
    interest: Option<Pair>,
    rebate: Option<Pair>,
    discount: Option<Pair>,
    until: Option<&str>,
) -> String {
    let mut items = vec![format!(r#""original":{}"#, money(amount))];
    for (label, item) in [("multa", fine), ("juros", interest), ("abatimento", rebate)] {
        if let Some(Pair { kind, value }) = item {
            let value = money(value);
            items.push(format!(
                r#""{label}":{{"modalidade":{kind},"valorPerc":{value}}}"#
            ));
        }
    }
    if let Some(Pair { kind, value }) = discount {
        let percent = format!(r#""valorPerc":{}"#, money(value));
        let how = match until {
            Some(date) => format!(r#""descontoDataFixa":[{{"data":"{date}",{percent}}}]"#),
            None => percent,
        };
        items.push(format!(r#""desconto":{{"modalidade":{kind},{how}}}"#));
    }
    items.join(",")
}

/// The number that `text` writes, when it is 1 to `longest` ASCII digits.
fn digits(text: &str, longest: usize) -> Option<i64> {
    let ok = (1..=longest).contains(&text.len()) && all_digits(text);
    ok.then(|| text.bytes().fold(0, |n, b| n * 10 + i64::from(b - b'0')))
}

/// The type and the value of a fine, interest, rebate or discount, or `None` when both are absent.
/// They come together, and the type is one of `kinds` (`rule`).
fn pair_of<'a>(
    function: &'static str,
    names: (&'static str, &'static str),
    rule: &'static str,
    kinds: &str,
    kind: Option<&'a str>,
    value: Option<&str>,
) -> Result<Option<Pair<'a>>, Error> {
    let (kind_name, value_name) = names;
    if kind.is_some_and(|k| k.len() != 1 || !kinds.contains(k)) {
        let message = "the type code is not one of the codes of the rule";
        return Err(invalid_argument(function, kind_name, rule, message));
    }
    match (kind, value) {
        (None, None) => Ok(None),
        (Some(kind), Some(value)) => {
            let value = cents(function, value_name, rule, value)?;
            Ok(Some(Pair { kind, value }))
        }
        _ => {
            let message = "the type and the value come together";
            Err(invalid_argument(function, value_name, rule, message))
        }
    }
}

/// The limit of a rebate or discount: the amount for a type in `amounts`, else 100 percent.
fn bound(pair: &Pair, amount: i64, amounts: &str) -> i64 {
    if amounts.contains(pair.kind) {
        amount
    } else {
        HUNDRED
    }
}

/// The end of the body: `chave`, then `solicitacaoPagador` with a message, then `}` (`pixCharge.R4`,
/// `R9`).
fn closing(function: &'static str, key: &str, message: Option<&str>) -> Result<String, Error> {
    let shown = match message {
        Some(text) => {
            let text = text_field(function, "message", "pixCharge.R9", 140, text)?;
            format!(r#","solicitacaoPagador":{text}"#)
        }
        None => String::new(),
    };
    Ok(format!(r#","chave":{key}{shown}}}"#))
}

#[cfg(test)]
mod tests;
