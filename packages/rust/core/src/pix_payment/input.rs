//! The fields of a refund request, for [`build_refund`](super::build_refund). The amount is text, such as `7.89`.

/// The fields of a refund request. The amount is text, such as `7.89`.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RefundInput {
    /// The amount in reais to give back (`pixPayment.R2`).
    pub amount: String,
    /// `ORIGINAL` or `RETIRADA` (`pixPayment.R3`). Without it, the PSP takes `ORIGINAL`.
    pub nature: Option<String>,
    /// The text shown to the payer, 1 to 140 characters (`pixPayment.R4`).
    pub description: Option<String>,
}
