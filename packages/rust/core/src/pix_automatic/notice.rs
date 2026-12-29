//! The notices the PSP sends about recurrences and their charges (`pixAutomatic.R14`-`R16`).

use crate::Error;
use crate::pix_body::{Body, Object};

/// A recurrence that changed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecurrenceNotice {
    /// The id of the recurrence.
    pub recurrence_id: String,
    /// `CRIADA`, `APROVADA`, `REJEITADA`, `EXPIRADA`, `CANCELADA`, or a status the API adds later.
    pub status: String,
    /// The code of the rejection or cancellation, if any.
    pub reason_code: Option<String>,
    /// The text of the rejection or cancellation, if any.
    pub reason: Option<String>,
}

/// A recurring charge that changed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecurringChargeNotice {
    /// The id of the recurrence.
    pub recurrence_id: String,
    /// The txid of the charge.
    pub txid: String,
    /// The status of the charge, as the PSP writes it.
    pub status: String,
    /// The amount in reais, such as `100.00`, if the PSP sends it.
    pub amount: Option<String>,
    /// The code of the rejection or cancellation, if any.
    pub reason_code: Option<String>,
    /// The text of the rejection or cancellation, if any.
    pub reason: Option<String>,
}

/// The recurrences of a notification, in order. Throws `invalid_input` for a body that is not the
/// JSON of a recurrence notification.
///
/// # Errors
///
/// `invalid_input` for a body without the list `recs`, or with a field that is wrong
/// (`pixAutomatic.R14`, `R15`).
pub fn get_recurrences(body: &str) -> Result<Vec<RecurrenceNotice>, Error> {
    const FUNCTION: &str = "pixAutomatic.getRecurrences";
    let read = Body::new(FUNCTION, "pixAutomatic.R14");
    let node = read.parse(body)?;
    read.required_list(&node, "recs", "pixAutomatic.R15")?
        .into_iter()
        .map(|item| notice(&read, item))
        .collect()
}

/// The recurring charges of a notification, in order. The errors are those of [`get_recurrences`],
/// with `pixAutomatic.R16` for a body without the list `cobsr`.
///
/// # Errors
///
/// `invalid_input` for a body without the list `cobsr`, or with a field that is wrong
/// (`pixAutomatic.R14`, `R16`).
pub fn get_charges(body: &str) -> Result<Vec<RecurringChargeNotice>, Error> {
    const FUNCTION: &str = "pixAutomatic.getCharges";
    let read = Body::new(FUNCTION, "pixAutomatic.R14");
    let node = read.parse(body)?;
    read.required_list(&node, "cobsr", "pixAutomatic.R16")?
        .into_iter()
        .map(|item| charge(&read, item))
        .collect()
}

/// A notice of a recurrence: the reason comes from `encerramento.rejeicao` when it is there and not
/// empty, else from `encerramento.cancelamento` (`pixAutomatic.R14`).
fn notice(read: &Body, node: &Object) -> Result<RecurrenceNotice, Error> {
    let end = read.child(node, "encerramento")?;
    let rejection = read.child(end, "rejeicao")?;
    let why = if rejection.is_empty() {
        read.child(end, "cancelamento")?
    } else {
        rejection
    };
    Ok(RecurrenceNotice {
        recurrence_id: read.text(node, "idRec")?.to_owned(),
        status: read.text(node, "status")?.to_owned(),
        reason_code: read.optional(why, "codigo")?.map(str::to_owned),
        reason: read.optional(why, "descricao")?.map(str::to_owned),
    })
}

/// A charge of a recurrence that changed: a notice with its txid and amount (`pixAutomatic.R16`).
fn charge(read: &Body, node: &Object) -> Result<RecurringChargeNotice, Error> {
    let base = notice(read, node)?;
    Ok(RecurringChargeNotice {
        recurrence_id: base.recurrence_id,
        txid: read.text(node, "txid")?.to_owned(),
        status: base.status,
        amount: read
            .optional_amount(read.child(node, "valor")?, "original")?
            .map(str::to_owned),
        reason_code: base.reason_code,
        reason: base.reason,
    })
}
#[cfg(test)]
mod tests;
