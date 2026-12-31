//! The invoices (NF-e) and events that the tax authority keeps for a company, from `NFeDistribuicaoDFe`, which needs
//! the company's own ICP-Brasil certificate (`receivedInvoice.R1`-`receivedInvoice.R10`).

mod document;
mod number;
mod reply;
mod tls;
mod types;
mod xml;

use ureq::tls::{Certificate, TlsConfig};

pub use self::types::{
    Company, DocumentType, Environment, EventSummary, GetByKeyRequest, GetByNsuRequest,
    InvoiceStatus, InvoiceSummary, ListSinceRequest, ReceivedDocument, ReceivedInvoiceOptions,
    ReceivedInvoicePage,
};

use self::number::{cnpj_of, cpf_of, nfe_key_of};
use self::reply::{Answer, bad_shape, failure, read};
use self::tls::{Mismatch, certificates_of, key_of, tls_of};
use crate::http::{Client, Form, MEBIBYTE};
use crate::{ApiError, ApiErrorKind, ClientOptions};

const PRODUCTION: &str = "https://www1.nfe.fazenda.gov.br";
const TEST: &str = "https://hom1.nfe.fazenda.gov.br";
const PATH: &str = "/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx";
const WSDL: &str = "http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe";
const SOAP_ACTION: &str =
    "\"http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe/nfeDistDFeInteresse\"";
const ADDRESS: &str = "receivedInvoice.R1";
const CERTIFICATE: &str = "receivedInvoice.R2";
const FIELDS: &str = "receivedInvoice.R3";
/// The IBGE codes of the states.
const STATES: [&str; 27] = [
    "11", "12", "13", "14", "15", "16", "17", "21", "22", "23", "24", "25", "26", "27", "28", "29",
    "31", "32", "33", "35", "41", "42", "43", "50", "51", "52", "53",
];

/// One of the three queries.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Query {
    Since,
    Nsu,
    Key,
}

impl Query {
    const fn function(self) -> &'static str {
        match self {
            Self::Since => "receivedInvoice.listSince",
            Self::Nsu => "receivedInvoice.getByNsu",
            Self::Key => "receivedInvoice.getByKey",
        }
    }

    /// The argument that the query is about.
    const fn field(self) -> &'static str {
        match self {
            Self::Since => "afterNsu",
            Self::Nsu => "nsu",
            Self::Key => "key",
        }
    }

    fn element(self, asked: &str) -> String {
        match self {
            Self::Since => format!("<distNSU><ultNSU>{asked}</ultNSU></distNSU>"),
            Self::Nsu => format!("<consNSU><NSU>{asked}</NSU></consNSU>"),
            Self::Key => format!("<consChNFe><chNFe>{asked}</chNFe></consChNFe>"),
        }
    }

    /// The argument as it is sent (`receivedInvoice.R3`).
    fn asked(self, value: &str) -> Result<String, ApiError> {
        if self == Self::Key {
            let key = nfe_key_of(value).filter(|key| key.get(20..22) == Some("55"));
            let message = "key is not a valid key of model 55";
            return key.ok_or_else(|| self.bad_input("key", message));
        }
        if !is_nsu(value) {
            let message = format!("{} must be text of 1 to 15 digits", self.field());
            return Err(self.bad_argument(self.field(), FIELDS, &message));
        }
        Ok(format!("{value:0>15}"))
    }

    fn bad_argument(self, field: &'static str, rule: &'static str, message: &str) -> ApiError {
        let kind = ApiErrorKind::InvalidArgument;
        ApiError::refused(kind, self.function(), field, rule, message)
    }

    fn bad_input(self, field: &'static str, message: &str) -> ApiError {
        let kind = ApiErrorKind::InvalidInput;
        ApiError::refused(kind, self.function(), field, FIELDS, message)
    }
}

/// A request that is ready to send.
struct Call {
    client: Client,
    base_url: String,
    tls: TlsConfig,
    body: String,
    asked: String,
}

/// The next documents after an NSU, at most 50, with the default options.
///
/// Keep `last_nsu` and send it as the next `after_nsu`. When `has_more` is false, wait one hour: a call before that, or
/// out of order, blocks the CNPJ for one hour, and each call during the block starts the hour again. After 60 days
/// without a call for a CPF or a base CNPJ (its first 8 characters) the service stops giving it NSU, and what comes
/// until the next call never gets one (`receivedInvoice.R7`).
///
/// # Errors
///
/// As [`list_since_with`].
pub fn list_since(request: &ListSinceRequest) -> Result<ReceivedInvoicePage, ApiError> {
    list_since_with(request, ReceivedInvoiceOptions::default())
}

/// [`list_since`] with options.
///
/// # Errors
///
/// `InvalidArgument` for a bad argument or option, such as a key that is not the one of the certificate.
/// `InvalidInput` for a tax id that is not valid, or a value that the service refused. `Auth` for a certificate that it
/// refused. `RateLimited` when the CNPJ is blocked: the message has the last NSU. `Network`, `Timeout`, and `Upstream`
/// for any other reply. Nothing is tried again.
pub fn list_since_with(
    request: &ListSinceRequest,
    options: impl Into<ReceivedInvoiceOptions>,
) -> Result<ReceivedInvoicePage, ApiError> {
    let after = request.after_nsu.as_deref().unwrap_or("0");
    let call = prepare(Query::Since, &request.company, after, options.into())?;
    let (answer, _) = ask(Query::Since, call)?;
    let (Some(last_nsu), Some(max_nsu)) = (answer.last_nsu, answer.max_nsu) else {
        return Err(bad_shape(Query::Since));
    };
    Ok(ReceivedInvoicePage {
        // Only a 138 has documents: after a 137 the caller waits, whatever its numbers.
        has_more: !answer.documents.is_empty() && number_of(&last_nsu) < number_of(&max_nsu),
        documents: answer.documents,
        last_nsu,
        max_nsu,
    })
}

/// The document of one NSU, or `None` when there is none, with the default options.
///
/// The service allows 20 calls an hour: count the ones of `get_by_nsu` and `get_by_key` together (`receivedInvoice.R7`).
///
/// # Errors
///
/// As [`list_since_with`].
pub fn get_by_nsu(request: &GetByNsuRequest) -> Result<Option<ReceivedDocument>, ApiError> {
    get_by_nsu_with(request, ReceivedInvoiceOptions::default())
}

/// [`get_by_nsu`] with options.
///
/// # Errors
///
/// As [`list_since_with`].
pub fn get_by_nsu_with(
    request: &GetByNsuRequest,
    options: impl Into<ReceivedInvoiceOptions>,
) -> Result<Option<ReceivedDocument>, ApiError> {
    let call = prepare(Query::Nsu, &request.company, &request.nsu, options.into())?;
    let (answer, asked) = ask(Query::Nsu, call)?;
    // Compared as numbers: 7 is 000000000000007.
    let digits = |nsu: &str| !nsu.is_empty() && nsu.bytes().all(|b| b.is_ascii_digit());
    one(Query::Nsu, answer, |document| {
        document
            .nsu
            .as_deref()
            .is_none_or(|nsu| digits(nsu) && number_of(nsu) == number_of(&asked))
    })
}

/// The invoice of one key, or `None` when there is none, with the default options.
///
/// The service allows 20 calls an hour: count the ones of `get_by_nsu` and `get_by_key` together (`receivedInvoice.R7`).
///
/// # Errors
///
/// As [`list_since_with`].
pub fn get_by_key(request: &GetByKeyRequest) -> Result<Option<ReceivedDocument>, ApiError> {
    get_by_key_with(request, ReceivedInvoiceOptions::default())
}

/// [`get_by_key`] with options.
///
/// # Errors
///
/// As [`list_since_with`].
pub fn get_by_key_with(
    request: &GetByKeyRequest,
    options: impl Into<ReceivedInvoiceOptions>,
) -> Result<Option<ReceivedDocument>, ApiError> {
    let call = prepare(Query::Key, &request.company, &request.key, options.into())?;
    let (answer, asked) = ask(Query::Key, call)?;
    one(Query::Key, answer, |document| {
        document.key.as_ref().is_none_or(|key| *key == asked)
    })
}

/// The one document of an answer. One that says it is another is `upstream` (`receivedInvoice.R6`).
fn one(
    query: Query,
    answer: Answer,
    is_asked: impl Fn(&ReceivedDocument) -> bool,
) -> Result<Option<ReceivedDocument>, ApiError> {
    let found = answer.documents.into_iter().next();
    if found.as_ref().is_some_and(|document| !is_asked(document)) {
        return Err(bad_shape(query));
    }
    Ok(found)
}

/// Sends one query and reads the reply, with the value asked for (`receivedInvoice.R4`, `receivedInvoice.R6`).
fn ask(query: Query, call: Call) -> Result<(Answer, String), ApiError> {
    let form = Form {
        authorization: None,
        content_type: "text/xml; charset=utf-8",
        accept: "text/xml",
        soap_action: Some(SOAP_ACTION),
        body: call.body,
    };
    let client = call.client.secured(call.base_url, call.tls);
    let reply = client.send(PATH, Some(&form), 16 * MEBIBYTE);
    let reply = reply.map_err(|(error, _)| error)?;
    if reply.status != 200 {
        let message = format!("HTTP {}", reply.status);
        return Err(failure(ApiErrorKind::Upstream, query, message));
    }
    Ok((read(query, &reply.body)?, call.asked))
}

/// Checks the options, then the fields in their order, then the pair (`receivedInvoice.R3`). It sends nothing.
fn prepare(
    query: Query,
    company: &Company,
    value: &str,
    options: ReceivedInvoiceOptions,
) -> Result<Call, ApiError> {
    let bad = |field, message| query.bad_argument(field, CERTIFICATE, message);
    let (client, fake) = server_of(query, options)?;
    let certificates = certificates_of(&company.certificate_pem).ok_or_else(|| {
        bad(
            "certificatePem",
            "certificatePem must be certificates in PEM",
        )
    })?;
    let key = key_of(&company.private_key_pem).ok_or_else(|| {
        let message = "privateKeyPem must be a key in PEM, not encrypted";
        bad("privateKeyPem", message)
    })?;
    let tax_id = tax_id_of(&company.tax_id)
        .ok_or_else(|| query.bad_input("taxId", "taxId is not a valid CNPJ or CPF"))?;
    let asked = query.asked(value)?;
    let (real, environment) = match company.environment {
        Environment::Production => (PRODUCTION, 1),
        Environment::Test => (TEST, 2),
    };
    let state = match company.state_code.as_deref() {
        None => String::new(),
        Some(state) if STATES.contains(&state) => format!("<cUFAutor>{state}</cUFAutor>"),
        Some(_) => {
            let message = "stateCode must be the IBGE code of a state";
            return Err(query.bad_argument("stateCode", FIELDS, message));
        }
    };
    let roots = fake.as_ref().map(|(_, roots)| roots.as_slice());
    let tls = tls_of(&certificates, key, roots).map_err(|mismatch| match mismatch {
        Mismatch::OtherKey => bad(
            "privateKeyPem",
            "privateKeyPem is not the key of certificatePem",
        ),
        Mismatch::WeakKey => bad(
            "certificatePem",
            "certificatePem has a key that the TLS refuses",
        ),
    })?;
    // Each value has passed a check of digits and capital letters: none needs an escape.
    let element = query.element(&asked);
    let content = format!("<tpAmb>{environment}</tpAmb>{state}{tax_id}{element}");
    Ok(Call {
        client,
        base_url: fake.map_or_else(|| real.to_owned(), |(address, _)| address),
        tls,
        body: envelope(&content),
        asked,
    })
}

/// The address of a fake server, and the only roots trusted for it.
type FakeServer = (String, Vec<Certificate<'static>>);

/// Checks the options: the address is one of a closed list (`receivedInvoice.R1`).
fn server_of(
    query: Query,
    options: ReceivedInvoiceOptions,
) -> Result<(Client, Option<FakeServer>), ApiError> {
    let bad = |field, message| query.bad_argument(field, ADDRESS, message);
    let base_url = options.base_url.clone();
    let client_options = ClientOptions {
        base_url: options.base_url,
        timeout: options.timeout,
        user_agent: options.user_agent,
    };
    let client = Client::new(query.function(), PRODUCTION, client_options)?;
    let address = match base_url {
        None => None,
        Some(url) => Some(fake_address(&url).ok_or_else(|| {
            let message = "baseUrl must be https://127.0.0.1:<port>/";
            bad("baseUrl", message)
        })?),
    };
    let fake = match (address, options.server_ca_pem) {
        (None, None) => None,
        (Some(address), Some(pem)) => {
            let message = "serverCaPem must be a certificate in PEM";
            let roots = certificates_of(&pem).ok_or_else(|| bad("serverCaPem", message))?;
            Some((address, roots))
        }
        _ => {
            let message = "baseUrl and serverCaPem go together";
            return Err(bad("serverCaPem", message));
        }
    };
    Ok((client, fake))
}

/// The address of a fake server without its last slash, or none for any other address.
fn fake_address(url: &str) -> Option<String> {
    let root = url.strip_suffix('/')?;
    let port = root.strip_prefix("https://127.0.0.1:")?;
    // Written back, the number must be the same text: no sign and no leading zero.
    let same = port
        .parse::<u16>()
        .is_ok_and(|number| number > 0 && number.to_string() == port);
    same.then(|| root.to_owned())
}

/// The CNPJ or CPF element (`receivedInvoice.R3`).
fn tax_id_of(value: &str) -> Option<String> {
    // The check digits of an all-zero CNPJ are right, but no company has it.
    let cnpj = cnpj_of(value).filter(|cnpj| cnpj.bytes().any(|b| b != b'0'));
    cnpj.map(|cnpj| format!("<CNPJ>{cnpj}</CNPJ>"))
        .or_else(|| cpf_of(value).map(|cpf| format!("<CPF>{cpf}</CPF>")))
}

/// Whether a text is 1 to 15 digits.
fn is_nsu(text: &str) -> bool {
    (1..=15).contains(&text.len()) && text.bytes().all(|b| b.is_ascii_digit())
}

/// Digits as a number that can be compared, whatever their count: how many there are after the zeros, then the text.
fn number_of(digits: &str) -> (usize, &str) {
    let digits = digits.trim_start_matches('0');
    (digits.len(), digits)
}

/// The SOAP 1.1 request (`receivedInvoice.R4`).
fn envelope(content: &str) -> String {
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
         <soap:Envelope xmlns:soap=\"http://schemas.xmlsoap.org/soap/envelope/\"><soap:Body>\
         <nfeDistDFeInteresse xmlns=\"{WSDL}\"><nfeDadosMsg>\
         <distDFeInt xmlns=\"http://www.portalfiscal.inf.br/nfe\" versao=\"1.01\">{content}</distDFeInt>\
         </nfeDadosMsg></nfeDistDFeInteresse></soap:Body></soap:Envelope>"
    )
}

#[cfg(test)]
mod tests;
