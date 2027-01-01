//! The requests, the options and the results.

use std::fmt;
use std::time::Duration;

use crate::ClientOptions;

/// The service to ask.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Environment {
    /// Real invoices. The default.
    #[default]
    Production,
    /// The test service.
    Test,
}

/// What every request needs. Its printed form shows only `environment` and `state_code`.
#[derive(Clone, Default, PartialEq, Eq)]
pub struct Company {
    /// The certificate of the company or person in PEM, then any others of its chain.
    pub certificate_pem: String,
    /// The key of the certificate in PEM, not encrypted. Keep it as you keep a password.
    pub private_key_pem: String,
    /// The CNPJ, letters included, or the CPF to read for, with or without its mask.
    pub tax_id: String,
    /// The default is [`Environment::Production`].
    pub environment: Environment,
    /// The IBGE code of a state, e.g. `35`.
    pub state_code: Option<String>,
}

impl fmt::Debug for Company {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Company")
            .field("environment", &self.environment)
            .field("state_code", &self.state_code)
            .finish_non_exhaustive()
    }
}

/// The input of [`list_since`](super::list_since).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ListSinceRequest {
    /// Who asks.
    pub company: Company,
    /// The `last_nsu` of the page before. `None` is `0`, the start.
    pub after_nsu: Option<String>,
}

/// The input of [`get_by_nsu`](super::get_by_nsu).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetByNsuRequest {
    /// Who asks.
    pub company: Company,
    /// 1 to 15 digits.
    pub nsu: String,
}

/// The input of [`get_by_key`](super::get_by_key).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetByKeyRequest {
    /// Who asks.
    pub company: Company,
    /// An NF-e key, of model 55.
    pub key: String,
}

/// The client options, and the root of a fake server (`receivedInvoice.R1`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ReceivedInvoiceOptions {
    /// Only `https://127.0.0.1:<port>/`, for a fake server. It goes with `server_ca_pem`.
    pub base_url: Option<String>,
    /// The only roots trusted for the fake server, in PEM. It goes with `base_url`.
    pub server_ca_pem: Option<String>,
    /// Time for the request, body included. The default is 10 seconds.
    pub timeout: Option<Duration>,
    /// The `User-Agent` header. The default is `brasil-interface/<version>`.
    pub user_agent: Option<String>,
}

impl From<ClientOptions> for ReceivedInvoiceOptions {
    fn from(options: ClientOptions) -> Self {
        let ClientOptions {
            base_url,
            timeout,
            user_agent,
        } = options;
        Self {
            base_url,
            server_ca_pem: None,
            timeout,
            user_agent,
        }
    }
}

/// The answer of [`list_since`](super::list_since) (`receivedInvoice.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReceivedInvoicePage {
    /// At most 50, in the order sent.
    pub documents: Vec<ReceivedDocument>,
    /// Keep it, and send it as the next `after_nsu`.
    pub last_nsu: String,
    /// The last NSU that the service has for the company.
    pub max_nsu: String,
    /// When false, wait one hour before the next call: an earlier one blocks the CNPJ.
    pub has_more: bool,
}

/// What a document is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DocumentType {
    /// `nfeProc`, a whole invoice.
    Invoice,
    /// `resNFe`.
    InvoiceSummary,
    /// `procEventoNFe`, a whole event.
    Event,
    /// `resEvento`.
    EventSummary,
    /// Any other document.
    Other,
    /// One that could not be read. Its NSU still counts.
    Unreadable,
}

/// One document. Its XML signature is not checked (`receivedInvoice.R9`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReceivedDocument {
    /// The NSU of the document.
    pub nsu: Option<String>,
    /// The schema that the service names, e.g. `resNFe_v1.01.xsd`.
    pub schema: Option<String>,
    /// What it is.
    pub r#type: DocumentType,
    /// The text as sent, to store. `None` for bad base64, gzip or UTF-8, or a text over 1 MiB.
    pub xml: Option<String>,
    /// The NF-e key, when the document has one of the right shape.
    pub key: Option<String>,
    /// `None` when a field of it, `status` apart, is absent, empty or comes twice.
    pub invoice: Option<InvoiceSummary>,
    /// `None` when a field of it is absent, empty or comes twice.
    pub event: Option<EventSummary>,
}

/// The status of an invoice.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InvoiceStatus {
    /// The tax authority authorized it.
    Authorized,
    /// The tax authority denied it.
    Denied,
    /// The issuer cancelled it.
    Cancelled,
}

/// The main fields of an invoice, as sent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InvoiceSummary {
    /// The CNPJ or CPF of the issuer.
    pub issuer_tax_id: String,
    /// The name of the issuer.
    pub issuer_name: String,
    /// When it was issued.
    pub issued_at: String,
    /// The total, a decimal text.
    pub total: String,
    /// `None` when the document does not say one of the three.
    pub status: Option<InvoiceStatus>,
}

/// The main fields of an event, as sent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EventSummary {
    /// The type, e.g. `110111` for a cancellation.
    pub code: String,
    /// The number of the event among the ones of its type.
    pub sequence: String,
    /// The type in words.
    pub description: String,
    /// When it happened.
    pub occurred_at: String,
    /// The protocol of the event.
    pub protocol: String,
}
