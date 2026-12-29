//! Pix Automatic: recurrence ids, the JSON bodies of a recurrence, and the notices of the PSP.
//!
//! The rules are `pixAutomatic.R1`-`R16`. The library sends and receives nothing.
//!
//! ```
//! use brasil_interface::pix_automatic;
//! let info = pix_automatic::get_recurrence_info("RR1234567820240115abcdefghijk").unwrap();
//! assert!(info.allows_retry);
//! assert_eq!(info.created_on, "2024-01-15");
//! ```

use crate::Error;
use crate::calendar::parse;
use crate::error::{invalid_argument, invalid_input};
use crate::generated_data::PIX_AUTOMATIC_CHOICES;
use crate::norm::{all_digits, bounded, trim};
use crate::pix_charge::is_valid_txid;
use crate::pix_fields::{cents, choice, document_member, money, text_field};

mod input;
mod notice;
pub use input::{ConfirmationInput, RecurrenceInput, RecurringChargeInput};
pub use notice::{RecurrenceNotice, RecurringChargeNotice, get_charges, get_recurrences};
#[cfg(test)]
mod tests;

/// The account types of a charge (`pixAutomatic.R12`).
const ACCOUNT_TYPES: [&str; 3] = ["CORRENTE", "POUPANCA", "PAGAMENTO"];
/// The largest location number, the largest integer JavaScript keeps exactly (`pixAutomatic.R8`).
const MAX_LOCATION: u64 = 9_007_199_254_740_991;

/// What a recurrence id says.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecurrenceIdInfo {
    /// Whether a charge can be tried again after its due date.
    pub allows_retry: bool,
    /// The ISPB of the institution that created it.
    pub ispb: String,
    /// The day it was created, `YYYY-MM-DD`.
    pub created_on: String,
}

/// Whether the value is a well-formed recurrence id (`pixAutomatic.R1`). Spaces at its ends are
/// not counted. Never fails: any bad value gives `false`.
#[must_use]
pub fn is_valid_recurrence_id(value: &str) -> bool {
    parts(value).is_some()
}

/// What a recurrence id says: whether it allows a retry, the ISPB and the creation day (`pixAutomatic.R2`).
///
/// # Errors
///
/// `invalid_input` for an id that [`is_valid_recurrence_id`] refuses (`pixAutomatic.R1`).
pub fn get_recurrence_info(value: &str) -> Result<RecurrenceIdInfo, Error> {
    let (allows_retry, ispb, created_on) = parts(value)
        .ok_or_else(|| invalid_input("pixAutomatic.getRecurrenceInfo", "pixAutomatic.R1"))?;
    Ok(RecurrenceIdInfo {
        allows_retry,
        ispb: ispb.to_owned(),
        created_on,
    })
}

/// The JSON body that creates a recurrence, for `POST /rec` of the Pix API. It sends nothing.
///
/// # Errors
///
/// `invalid_argument` for the first field that is wrong, in the order of [`RecurrenceInput`]
/// (`pixAutomatic.R4`-`R8`).
pub fn build_recurrence(fields: &RecurrenceInput) -> Result<String, Error> {
    const FUNCTION: &str = "pixAutomatic.buildRecurrence";
    let rule = "pixAutomatic.R4";
    let contract = text_field(FUNCTION, "contract", rule, rule, 35, &fields.contract)?;
    let document = document_member(FUNCTION, rule, &fields.payer_tax_id)?;
    let name = text_field(FUNCTION, "payerName", rule, rule, 140, &fields.payer_name)?;
    let start = day(FUNCTION, "startDate", &fields.start_date)?;
    let frequency = choice(
        FUNCTION,
        "frequency",
        "pixAutomatic.R5",
        choices("frequency"),
        &fields.frequency,
    )?;
    let policy = choice(
        FUNCTION,
        "retryPolicy",
        "pixAutomatic.R5",
        choices("retryPolicy"),
        &fields.retry_policy,
    )?;
    let end = match fields.end_date.as_deref() {
        Some(end) => {
            let end = day(FUNCTION, "endDate", end)?;
            if end < start {
                let message = "the end is before the start";
                return Err(invalid_argument(
                    FUNCTION,
                    "endDate",
                    "pixAutomatic.R6",
                    message,
                ));
            }
            format!(r#""dataFinal":"{end}","#)
        }
        None => String::new(),
    };
    let object = match fields.description.as_deref() {
        Some(text) => format!(
            r#","objeto":{}"#,
            text_field(FUNCTION, "description", rule, rule, 35, text)?
        ),
        None => String::new(),
    };
    let value = value_of(
        FUNCTION,
        fields.amount.as_deref(),
        fields.minimum_amount.as_deref(),
    )?;
    let loc = match fields.location.as_deref() {
        Some(text) => format!(r#","loc":{}"#, location(FUNCTION, text)?),
        None => String::new(),
    };
    let journey = match fields.txid.as_deref() {
        Some(txid) if !(is_valid_txid(txid) && trim(txid) == txid) => {
            let message = "the txid is a txid of the Pix API, with no space around it";
            return Err(invalid_argument(
                FUNCTION,
                "txid",
                "pixAutomatic.R8",
                message,
            ));
        }
        Some(txid) => format!(r#","ativacao":{{"dadosJornada":{{"txid":"{txid}"}}}}"#),
        None => String::new(),
    };
    let link = format!(
        r#""vinculo":{{"contrato":{contract},"devedor":{{{document},"nome":{name}}}{object}}}"#
    );
    let calendar =
        format!(r#""calendario":{{"dataInicial":"{start}",{end}"periodicidade":"{frequency}"}}"#);
    Ok(format!(
        r#"{{{link},{calendar}{value},"politicaRetentativa":"{policy}"{loc}{journey}}}"#
    ))
}

/// The JSON body that asks the payer to confirm a recurrence, for `POST /solicrec` of the Pix API.
/// It sends nothing.
///
/// # Errors
///
/// `invalid_argument` for the first field that is wrong, in the order of [`ConfirmationInput`]
/// (`pixAutomatic.R9`-`R11`).
pub fn build_confirmation(fields: &ConfirmationInput) -> Result<String, Error> {
    const FUNCTION: &str = "pixAutomatic.buildConfirmation";
    let id = recurrence_id(FUNCTION, &fields.recurrence_id)?;
    let expires = &fields.expires_at;
    if !expires_at_is_valid(expires) {
        let message = "expiresAt must be a time of RFC 3339 on a day that exists";
        return Err(invalid_argument(
            FUNCTION,
            "expiresAt",
            "pixAutomatic.R10",
            message,
        ));
    }
    let rule = "pixAutomatic.R11";
    let document = document_member(FUNCTION, rule, &fields.payer_tax_id)?;
    let ispb = &fields.ispb;
    if !is_ispb(ispb) {
        let message = "ispb must be 8 characters of 0-9 and A-Z";
        return Err(invalid_argument(FUNCTION, "ispb", rule, message));
    }
    let account = text_field(FUNCTION, "account", rule, rule, 20, &fields.account)?;
    let branch = member(
        FUNCTION,
        "agencia",
        "branch",
        rule,
        4,
        fields.branch.as_deref(),
    )?;
    Ok(format!(
        r#"{{"idRec":"{id}","calendario":{{"dataExpiracaoSolicitacao":"{expires}"}},"destinatario":{{{branch}"conta":{account},{document},"ispbParticipante":"{ispb}"}}}}"#
    ))
}

/// The JSON body of a charge of a recurrence, for `PUT /cobr/{txid}` or `POST /cobr` of the Pix
/// API. It sends nothing.
///
/// # Errors
///
/// `invalid_argument` for the first field that is wrong, in the order of [`RecurringChargeInput`]
/// (`pixAutomatic.R4`-`R13`).
pub fn build_charge(fields: &RecurringChargeInput) -> Result<String, Error> {
    const FUNCTION: &str = "pixAutomatic.buildCharge";
    let id = recurrence_id(FUNCTION, &fields.recurrence_id)?;
    let amount = money(cents(
        FUNCTION,
        "amount",
        "pixAutomatic.R7",
        &fields.amount,
    )?);
    let due = day(FUNCTION, "dueDate", &fields.due_date)?;
    let rule = "pixAutomatic.R11";
    let account = text_field(FUNCTION, "account", rule, rule, 20, &fields.account)?;
    let kind = choice(
        FUNCTION,
        "accountType",
        "pixAutomatic.R12",
        &ACCOUNT_TYPES,
        &fields.account_type,
    )?;
    let branch = member(
        FUNCTION,
        "agencia",
        "branch",
        rule,
        4,
        fields.branch.as_deref(),
    )?;
    let flag = fields.adjust_to_business_day.as_deref().unwrap_or("true");
    let adjust = choice(
        FUNCTION,
        "adjustToBusinessDay",
        "pixAutomatic.R13",
        &["true", "false"],
        flag,
    )?;
    let message = member(
        FUNCTION,
        "infoAdicional",
        "message",
        "pixAutomatic.R4",
        140,
        fields.message.as_deref(),
    )?;
    Ok(format!(
        r#"{{"idRec":"{id}",{message}"calendario":{{"dataDeVencimento":"{due}"}},"valor":{{"original":{amount}}},"ajusteDiaUtil":{adjust},"recebedor":{{{branch}"conta":{account},"tipoConta":"{kind}"}}}}"#
    ))
}

/// The parts of a well-formed recurrence id: whether it allows a retry, the ISPB, and the creation
/// day as `YYYY-MM-DD`. The id is 29 characters: `R`, `R` or `N`, the ISPB, the day as `YYYYMMDD`,
/// and 11 letters or digits (`pixAutomatic.R1`).
fn parts(value: &str) -> Option<(bool, &str, String)> {
    let id = bounded(value)?;
    // `shaped` checks the lengths, so a part that is not there is empty and fails it.
    let kind = id.get(1..2).unwrap_or_default();
    let ispb = id.get(2..10).unwrap_or_default();
    let date = id.get(10..18).unwrap_or_default();
    let tail = id.get(18..).unwrap_or_default();
    let shaped = id.len() == 29
        && id.starts_with('R')
        && matches!(kind, "R" | "N")
        && ispb.len() == 8
        && ispb
            .bytes()
            .all(|c| c.is_ascii_digit() || c.is_ascii_uppercase())
        && date.len() == 8
        && date.bytes().all(|c| c.is_ascii_digit())
        && tail.len() == 11
        && tail.bytes().all(|c| c.is_ascii_alphanumeric());
    if !shaped {
        return None;
    }
    let created = format!(
        "{}-{}-{}",
        date.get(..4).unwrap_or_default(),
        date.get(4..6).unwrap_or_default(),
        date.get(6..8).unwrap_or_default()
    );
    parse(&created).map(|_| (kind == "R", ispb, created))
}

/// The recurrence id, trimmed, when [`is_valid_recurrence_id`] accepts it (`pixAutomatic.R9`).
fn recurrence_id<'a>(function: &'static str, value: &'a str) -> Result<&'a str, Error> {
    let id = trim(value);
    if is_valid_recurrence_id(id) {
        Ok(id)
    } else {
        let message = "recurrenceId must be a recurrence id";
        Err(invalid_argument(
            function,
            "recurrenceId",
            "pixAutomatic.R9",
            message,
        ))
    }
}

/// The text when it is a day that exists, `YYYY-MM-DD` (`pixAutomatic.R6`).
fn day<'a>(function: &'static str, field: &'static str, text: &'a str) -> Result<&'a str, Error> {
    if parse(text).is_some() {
        Ok(text)
    } else {
        let message = "the day must exist, as YYYY-MM-DD";
        Err(invalid_argument(
            function,
            field,
            "pixAutomatic.R6",
            message,
        ))
    }
}

/// Whether the text is an ISPB: 8 characters of `0-9` and `A-Z` (`pixAutomatic.R11`).
fn is_ispb(text: &str) -> bool {
    text.len() == 8
        && text
            .bytes()
            .all(|b| b.is_ascii_digit() || b.is_ascii_uppercase())
}

/// Whether the text is a time of RFC 3339 on a day that exists: `YYYY-MM-DDTHH:MM:SS`, a fraction
/// if any, and `Z` or an offset `±HH:MM`, with a capital `T` and `Z` (`pixAutomatic.R10`).
fn expires_at_is_valid(text: &str) -> bool {
    let (Some(day), Some(rest)) = (text.get(..10), text.get(10..)) else {
        return false;
    };
    parse(day).is_some() && clock(rest)
}

/// The time of an expiry after its day: see [`expires_at_is_valid`].
fn clock(text: &str) -> bool {
    let Some(rest) = text.strip_prefix('T') else {
        return false;
    };
    let Some((hms, tail)) = rest.split_at_checked(8) else {
        return false;
    };
    let clock = hms.split(':').collect::<Vec<_>>();
    if !matches!(clock.as_slice(), [h, m, s] if two_digits(h, 23) && two_digits(m, 59) && two_digits(s, 59))
    {
        return false;
    }
    let tail = match tail.strip_prefix('.') {
        Some(more) => {
            let rest = more.trim_start_matches(|c: char| c.is_ascii_digit());
            if rest.len() == more.len() {
                return false;
            }
            rest
        }
        None => tail,
    };
    tail.strip_prefix(['+', '-']).map_or_else(
        || tail == "Z",
        |offset| {
            offset
                .split_once(':')
                .is_some_and(|(h, m)| two_digits(h, 23) && two_digits(m, 59))
        },
    )
}

/// Two digits that make a number up to `max`, such as `23` for an hour.
fn two_digits(text: &str, max: u8) -> bool {
    text.len() == 2
        && text.bytes().all(|c| c.is_ascii_digit())
        && text.parse::<u8>().is_ok_and(|n| n <= max)
}

/// The member `"key":text,` with the comma after it, or nothing when the field is absent.
fn member(
    function: &'static str,
    key: &str,
    field: &'static str,
    rule: &'static str,
    max: usize,
    value: Option<&str>,
) -> Result<String, Error> {
    value.map_or(Ok(String::new()), |text| {
        let text = text_field(function, field, rule, rule, max, text)?;
        Ok(format!(r#""{key}":{text},"#))
    })
}

/// The `valor` member of a recurrence, with the comma before it: the fixed amount, or the lowest
/// maximum the payer can set. Both together are refused (`pixAutomatic.R7`).
fn value_of(
    function: &'static str,
    amount: Option<&str>,
    minimum: Option<&str>,
) -> Result<String, Error> {
    let rule = "pixAutomatic.R7";
    let fixed = amount
        .map(|text| cents(function, "amount", rule, text))
        .transpose()?;
    let floor = minimum
        .map(|text| cents(function, "minimumAmount", rule, text))
        .transpose()?;
    match (fixed, floor) {
        (None, None) => Ok(String::new()),
        (Some(amount), None) => Ok(format!(r#","valor":{{"valorRec":{}}}"#, money(amount))),
        (None, Some(floor)) => Ok(format!(
            r#","valor":{{"valorMinimoRecebedor":{}}}"#,
            money(floor)
        )),
        (Some(_), Some(_)) => {
            let message = "the amount and the minimum amount do not go together";
            Err(invalid_argument(function, "minimumAmount", rule, message))
        }
    }
}

/// A location number: 1 to 16 digits, up to 9007199254740991, written without leading zeros
/// (`pixAutomatic.R8`).
fn location(function: &'static str, text: &str) -> Result<u64, Error> {
    let number = ((1..=16).contains(&text.len()) && all_digits(text))
        .then(|| text.parse::<u64>().ok())
        .flatten();
    number.filter(|&n| n <= MAX_LOCATION).ok_or_else(|| {
        let message = "location must be 0 to 9007199254740991";
        invalid_argument(function, "location", "pixAutomatic.R8", message)
    })
}

/// The codes the Pix API takes in a field (`pixAutomatic.R5`).
fn choices(field: &str) -> &'static [&'static str] {
    PIX_AUTOMATIC_CHOICES
        .iter()
        .find(|(name, _)| *name == field)
        .map_or(&[], |(_, codes)| *codes)
}
