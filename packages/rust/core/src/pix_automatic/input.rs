//! The fields of the requests of Pix Automatic, for the three build functions. The amounts and
//! the days are text, as the caller has them.

/// The fields of a recurrence, for [`build_recurrence`](super::build_recurrence).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RecurrenceInput {
    /// The number of the contract, 1 to 35 characters (`pixAutomatic.R4`).
    pub contract: String,
    /// The CPF or CNPJ of the payer, masked or not (`pixAutomatic.R4`).
    pub payer_tax_id: String,
    /// The name of the payer, 1 to 140 characters (`pixAutomatic.R4`).
    pub payer_name: String,
    /// The first day, `YYYY-MM-DD` (`pixAutomatic.R6`).
    pub start_date: String,
    /// `SEMANAL`, `MENSAL`, `TRIMESTRAL`, `SEMESTRAL` or `ANUAL` (`pixAutomatic.R5`).
    pub frequency: String,
    /// `NAO_PERMITE` or `PERMITE_3R_7D` (`pixAutomatic.R5`).
    pub retry_policy: String,
    /// The last day, `YYYY-MM-DD`, not before the first (`pixAutomatic.R6`). Without it, there is no end.
    pub end_date: Option<String>,
    /// What is charged, 1 to 35 characters (`pixAutomatic.R4`).
    pub description: Option<String>,
    /// The fixed amount in reais (`pixAutomatic.R7`).
    pub amount: Option<String>,
    /// When the amount varies, the lowest maximum the payer can set (`pixAutomatic.R7`).
    pub minimum_amount: Option<String>,
    /// The number of the location, to show a QR code (`pixAutomatic.R8`).
    pub location: Option<String>,
    /// The txid of the charge paid when the payer authorises (`pixAutomatic.R8`).
    pub txid: Option<String>,
}

/// The fields of a request that asks the payer to confirm a recurrence, for
/// [`build_confirmation`](super::build_confirmation).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ConfirmationInput {
    /// The recurrence id (`pixAutomatic.R9`).
    pub recurrence_id: String,
    /// When the request expires, such as `2026-01-31T23:59:59-03:00` (`pixAutomatic.R10`).
    pub expires_at: String,
    /// The CPF or CNPJ of the payer, masked or not (`pixAutomatic.R11`).
    pub payer_tax_id: String,
    /// The ISPB of the PSP of the payer, 8 characters of `0-9` and `A-Z` (`pixAutomatic.R11`).
    pub ispb: String,
    /// The account of the payer, 1 to 20 characters (`pixAutomatic.R11`).
    pub account: String,
    /// The branch of the payer, 1 to 4 characters (`pixAutomatic.R11`).
    pub branch: Option<String>,
}

/// The fields of a charge of a recurrence, for [`build_charge`](super::build_charge).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RecurringChargeInput {
    /// The recurrence id (`pixAutomatic.R9`).
    pub recurrence_id: String,
    /// The amount in reais (`pixAutomatic.R7`).
    pub amount: String,
    /// The due date, `YYYY-MM-DD` (`pixAutomatic.R6`).
    pub due_date: String,
    /// The account that receives, 1 to 20 characters (`pixAutomatic.R11`).
    pub account: String,
    /// `CORRENTE`, `POUPANCA` or `PAGAMENTO` (`pixAutomatic.R12`).
    pub account_type: String,
    /// The branch that receives, 1 to 4 characters (`pixAutomatic.R11`).
    pub branch: Option<String>,
    /// `true` or `false`: move a due date that is not a business day to the next one. Without it,
    /// `true` (`pixAutomatic.R13`).
    pub adjust_to_business_day: Option<String>,
    /// The text shown to the payer, 1 to 140 characters (`pixAutomatic.R4`).
    pub message: Option<String>,
}
