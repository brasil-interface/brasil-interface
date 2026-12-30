//! The fields of the charge functions, as the library and the command line take them.

/// The fields of an immediate charge, for [`build_immediate`](super::build_immediate). The amount is text, such as `37.00`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ImmediateChargeInput {
    /// The Pix key that receives (`pixCharge.R4`).
    pub receiver: String,
    /// The amount in reais (`pixCharge.R5`).
    pub amount: String,
    /// The CPF or CNPJ of the payer, masked or not (`pixCharge.R6`). Comes with `payer_name`.
    pub payer_tax_id: Option<String>,
    /// The name of the payer, 1 to 200 characters (`pixCharge.R7`).
    pub payer_name: Option<String>,
    /// The time to live in seconds (`pixCharge.R8`). Without it, one day.
    pub expiration: Option<String>,
    /// The text shown to the payer, 1 to 140 characters (`pixCharge.R9`).
    pub message: Option<String>,
}

/// The fields of a charge with a due date, for [`build_due`](super::build_due). The amount is text, such as `123.45`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct DueChargeInput {
    /// The Pix key that receives (`pixCharge.R4`).
    pub receiver: String,
    /// The amount in reais (`pixCharge.R5`).
    pub amount: String,
    /// The due date, `YYYY-MM-DD` (`pixCharge.R10`).
    pub due_date: String,
    /// The CPF or CNPJ of the payer, masked or not (`pixCharge.R6`).
    pub payer_tax_id: String,
    /// The name of the payer, 1 to 200 characters (`pixCharge.R7`).
    pub payer_name: String,
    /// For how many days after the due date it can be paid (`pixCharge.R11`). Without it, 30.
    pub validity_days: Option<String>,
    /// `1` fixed amount, `2` percent (`pixCharge.R12`).
    pub fine_type: Option<String>,
    /// The value of the fine (`pixCharge.R12`).
    pub fine_value: Option<String>,
    /// `1` to `8`: amount or percent, per day, month or year, in calendar or business days (`pixCharge.R13`).
    pub interest_type: Option<String>,
    /// The value of the interest (`pixCharge.R13`).
    pub interest_value: Option<String>,
    /// `1` fixed amount, `2` percent (`pixCharge.R14`).
    pub rebate_type: Option<String>,
    /// The value of the rebate (`pixCharge.R14`).
    pub rebate_value: Option<String>,
    /// `1` and `2` until `discount_date`; `3` to `6` for each day of early payment (`pixCharge.R15`).
    pub discount_type: Option<String>,
    /// The value of the discount (`pixCharge.R15`).
    pub discount_value: Option<String>,
    /// The last day of a discount of type `1` or `2` (`pixCharge.R15`).
    pub discount_date: Option<String>,
    /// The text shown to the payer, 1 to 140 characters (`pixCharge.R9`).
    pub message: Option<String>,
}

/// Options for [`get_last_payment_date_with`](super::get_last_payment_date_with). The default is the national holidays only.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetLastPaymentDateOptions {
    /// A UF code, e.g. `"SP"`. Adds that UF's holidays to the national ones.
    pub uf: Option<String>,
}
