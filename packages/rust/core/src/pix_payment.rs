//! Received Pix: the notifications the PSP sends to your webhook, and the refund request.
//!
//! The rules are `pixPayment.R1`-`R8`. The library receives and sends nothing.
//!
//! ```
//! use brasil_interface::pix_payment::{self, RefundInput};
//! let body = pix_payment::build_refund(&RefundInput {
//!     amount: "7.89".to_owned(),
//!     ..Default::default()
//! })
//! .unwrap();
//! assert_eq!(body, r#"{"valor":"7.89"}"#);
//! ```

use crate::Error;
use crate::pix_body::Body;
use crate::pix_fields::{cents, choice, money, text_field};

mod input;
pub use input::RefundInput;
#[cfg(test)]
mod tests;

/// A received Pix.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PixPaymentInfo {
    /// The end-to-end id, unique for each Pix.
    pub end_to_end_id: String,
    /// The amount in reais, such as `110.00`.
    pub amount: String,
    /// When it was paid, as the PSP writes it.
    pub paid_at: String,
    /// The txid of the charge it pays, if any.
    pub txid: Option<String>,
    /// The Pix key that received.
    pub receiver: Option<String>,
    /// The text the payer wrote.
    pub message: Option<String>,
}

/// A refund of a received Pix.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PixRefundInfo {
    /// The end-to-end id of the Pix.
    pub end_to_end_id: String,
    /// The id the receiver gave the refund.
    pub refund_id: String,
    /// The id of the refund in the Pix system (`rtrId`).
    pub return_id: String,
    /// The amount in reais.
    pub amount: String,
    /// `EM_PROCESSAMENTO`, `DEVOLVIDO`, `NAO_REALIZADO`, or a status the API adds later.
    pub status: String,
    /// `ORIGINAL` or `RETIRADA`. Without it in the body, `ORIGINAL`.
    pub nature: String,
    /// When the refund was asked for, as the PSP writes it.
    pub requested_at: Option<String>,
    /// When the refund was settled, as the PSP writes it.
    pub settled_at: Option<String>,
    /// Why it was refused, if it was.
    pub reason: Option<String>,
}

/// A charge that changed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PixChargeNotice {
    /// `immediate` or `due`.
    pub r#type: String,
    /// The txid of the charge.
    pub txid: String,
    /// `ATIVA`, `CONCLUIDA` and others, as the PSP writes it.
    pub status: String,
    /// The amount in reais, such as `37.00`, if the PSP sends it.
    pub amount: Option<String>,
    /// The Pix code to copy and paste.
    pub pix_code: Option<String>,
}

/// The JSON body that asks for a refund, for `PUT /pix/{e2eid}/devolucao/{id}` of the Pix API. It
/// sends nothing.
///
/// # Errors
///
/// `invalid_argument` for the first field that is wrong, in the order of [`RefundInput`]
/// (`pixPayment.R1`-`R4`).
pub fn build_refund(fields: &RefundInput) -> Result<String, Error> {
    const FUNCTION: &str = "pixPayment.buildRefund";
    let amount = money(cents(FUNCTION, "amount", "pixPayment.R2", &fields.amount)?);
    let mut body = format!(r#"{{"valor":{amount}"#);
    if let Some(nature) = &fields.nature {
        let codes = ["ORIGINAL", "RETIRADA"];
        let nature = choice(FUNCTION, "nature", "pixPayment.R3", &codes, nature)?;
        body = format!(r#"{body},"natureza":"{nature}""#);
    }
    if let Some(description) = &fields.description {
        let rule = "pixPayment.R4";
        let text = text_field(FUNCTION, "description", rule, rule, 140, description)?;
        body = format!(r#"{body},"descricao":{text}"#);
    }
    Ok(format!("{body}}}"))
}

/// The payments of a notification, in order. A notification does not prove the payment: check
/// that the sender is the PSP, or ask the PSP with `GET /pix/{e2eid}` before you deliver.
///
/// # Errors
///
/// `invalid_input` for a body that is not the JSON of a Pix notification (`pixPayment.R5`, `R6`).
pub fn get_payments(body: &str) -> Result<Vec<PixPaymentInfo>, Error> {
    const FUNCTION: &str = "pixPayment.getPayments";
    let read = Body::new(FUNCTION, "pixPayment.R5");
    let node = read.parse(body)?;
    let items = read.required_list(&node, "pix", "pixPayment.R6")?;
    items
        .into_iter()
        .map(|pix| -> Result<PixPaymentInfo, Error> {
            Ok(PixPaymentInfo {
                end_to_end_id: read.text(pix, "endToEndId")?.to_owned(),
                amount: read.amount(pix, "valor")?.to_owned(),
                paid_at: read.text(pix, "horario")?.to_owned(),
                txid: read.optional(pix, "txid")?.map(str::to_owned),
                receiver: read.optional(pix, "chave")?.map(str::to_owned),
                message: read.optional(pix, "infoPagador")?.map(str::to_owned),
            })
        })
        .collect()
}

/// The refunds of every payment of a notification, in order. The errors are those of
/// [`get_payments`], with `pixPayment.R7` for a body without the list `pix`.
///
/// # Errors
///
/// `invalid_input` for a body that is not the JSON of a Pix notification (`pixPayment.R5`, `R7`).
pub fn get_refunds(body: &str) -> Result<Vec<PixRefundInfo>, Error> {
    const FUNCTION: &str = "pixPayment.getRefunds";
    let read = Body::new(FUNCTION, "pixPayment.R5");
    let node = read.parse(body)?;
    let mut refunds = Vec::new();
    for pix in read.required_list(&node, "pix", "pixPayment.R7")? {
        let end_to_end_id = read.text(pix, "endToEndId")?;
        for refund in read
            .list(pix, "devolucoes", "pixPayment.R5")?
            .unwrap_or_default()
        {
            let times = read.object(refund, "horario")?;
            refunds.push(PixRefundInfo {
                end_to_end_id: end_to_end_id.to_owned(),
                refund_id: read.text(refund, "id")?.to_owned(),
                return_id: read.text(refund, "rtrId")?.to_owned(),
                amount: read.amount(refund, "valor")?.to_owned(),
                status: read.text(refund, "status")?.to_owned(),
                nature: read
                    .optional(refund, "natureza")?
                    .unwrap_or("ORIGINAL")
                    .to_owned(),
                requested_at: read.optional(times, "solicitacao")?.map(str::to_owned),
                settled_at: read.optional(times, "liquidacao")?.map(str::to_owned),
                reason: read.optional(refund, "motivo")?.map(str::to_owned),
            });
        }
    }
    Ok(refunds)
}

/// The charges of a charge notification: the immediate ones, then the ones with a due date.
///
/// # Errors
///
/// `invalid_input` for a body without the list `cobs` or `cobsv`, or with a field that is wrong
/// (`pixPayment.R5`, `R8`).
pub fn get_charges(body: &str) -> Result<Vec<PixChargeNotice>, Error> {
    const FUNCTION: &str = "pixPayment.getCharges";
    let read = Body::new(FUNCTION, "pixPayment.R5");
    let node = read.parse(body)?;
    let immediate = read.list(&node, "cobs", "pixPayment.R8")?;
    let due = read.list(&node, "cobsv", "pixPayment.R8")?;
    if immediate.is_none() && due.is_none() {
        return Err(read.bad("pixPayment.R8"));
    }
    let mut notices = Vec::new();
    for (kind, charges) in [("immediate", immediate), ("due", due)] {
        for charge in charges.unwrap_or_default() {
            let value = read.child(charge, "valor")?;
            notices.push(PixChargeNotice {
                r#type: kind.to_owned(),
                txid: read.text(charge, "txid")?.to_owned(),
                status: read.text(charge, "status")?.to_owned(),
                amount: read.optional_amount(value, "original")?.map(str::to_owned),
                pix_code: read.optional(charge, "pixCopiaECola")?.map(str::to_owned),
            });
        }
    }
    Ok(notices)
}
