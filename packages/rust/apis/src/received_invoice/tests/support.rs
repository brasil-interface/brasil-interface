//! How to read the shared cases: `about`, at the top of the file, says it.

use std::fmt::Write as _;
use std::io::Write as _;
use std::sync::LazyLock;
use std::thread;
use std::time::Duration;

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use flate2::Compression;
use flate2::write::GzEncoder;
use serde_json::{Map, Value, json};

use super::super::{
    Company, DocumentType, Environment, GetByKeyRequest, GetByNsuRequest, InvoiceStatus,
    ListSinceRequest, ReceivedDocument, ReceivedInvoiceOptions, ReceivedInvoicePage,
    get_by_key_with, get_by_nsu_with, list_since_with,
};
use super::certificates::INVENTED;
use super::server::Fake;
use crate::ApiError;

pub type Fields = Map<String, Value>;

pub static CASES: LazyLock<Value> = LazyLock::new(|| {
    serde_json::from_str(include_str!(
        "../../../../../../spec/domains/receivedInvoice/cases.json"
    ))
    .unwrap()
});

pub fn list(name: &str) -> &'static [Value] {
    CASES[name].as_array().unwrap()
}

/// Whether Rust can do what a case needs. The compiler refuses the rest.
pub fn runs(case: &Value) -> bool {
    let refused = ["nullRequest", "wrongType", "unknownName", "anyEnvironment"];
    let needs = case["needs"].as_array();
    !needs.is_some_and(|needs| {
        needs
            .iter()
            .any(|need| refused.contains(&need.as_str().unwrap()))
    })
}

/// Checks each item, 8 at a time, and says all that failed.
pub fn check_all<T: Sync>(items: &[T], check: impl Fn(&T) -> Result<(), String> + Sync) {
    let share = items.len().div_ceil(8);
    let failed: Vec<String> = thread::scope(|scope| {
        let parts: Vec<_> = items
            .chunks(share)
            .map(|part| {
                let check = &check;
                scope.spawn(move || {
                    part.iter()
                        .filter_map(|item| check(item).err())
                        .collect::<Vec<_>>()
                })
            })
            .collect();
        parts
            .into_iter()
            .flat_map(|part| part.join().unwrap())
            .collect()
    });
    assert!(failed.is_empty(), "{}", failed.join("\n"));
}

/// The maps one after the other; a later value wins.
pub fn merged(all: &[&Value]) -> Fields {
    all.iter()
        .filter_map(|each| each.as_object())
        .flat_map(Clone::clone)
        .collect()
}

/// A field as text, with the PEM in the place of its names.
fn text(fields: &Fields, name: &str) -> Option<String> {
    match fields.get(name)? {
        Value::Null => None,
        Value::String(text) => Some(text.clone()),
        value => {
            let names = value["pem"].as_array().unwrap().iter();
            Some(
                names
                    .map(|name| INVENTED.pems[name.as_str().unwrap()].as_str())
                    .collect(),
            )
        }
    }
}

fn plain(fields: &Fields, name: &str) -> String {
    text(fields, name).unwrap_or_default()
}

/// The good fields of a function, with a change.
pub fn fields_of(function: &str, change: &Value) -> Fields {
    let base = &CASES["base"];
    merged(&[&base["request"], &base[function], change])
}

fn company(fields: &Fields) -> Company {
    Company {
        certificate_pem: plain(fields, "certificatePem"),
        private_key_pem: plain(fields, "privateKeyPem"),
        tax_id: plain(fields, "taxId"),
        environment: match text(fields, "environment").as_deref() {
            Some("test") => Environment::Test,
            // A bad one cannot be passed: it is left out.
            _ => Environment::Production,
        },
        state_code: text(fields, "stateCode"),
    }
}

pub fn list_request(change: &Value) -> ListSinceRequest {
    let fields = fields_of("listSince", change);
    ListSinceRequest {
        company: company(&fields),
        after_nsu: text(&fields, "afterNsu"),
    }
}

pub fn options_of(fields: &Fields) -> ReceivedInvoiceOptions {
    ReceivedInvoiceOptions {
        base_url: text(fields, "baseUrl"),
        server_ca_pem: text(fields, "serverCaPem"),
        // No time can be under 0.
        timeout: fields
            .get("timeout")
            .and_then(Value::as_f64)
            .map(|seconds| Duration::try_from_secs_f64(seconds).unwrap_or_default()),
        ..ReceivedInvoiceOptions::default()
    }
}

/// The options for a fake server, with a change.
pub fn options_for(server: &Fake, change: &Value) -> ReceivedInvoiceOptions {
    let address = json!({"baseUrl": server.url()});
    options_of(&merged(&[&address, &CASES["base"]["options"], change]))
}

/// Calls a function, and gives the result with the names of the rules.
pub fn run(
    function: &str,
    change: &Value,
    options: ReceivedInvoiceOptions,
) -> Result<Value, ApiError> {
    let fields = fields_of(function, change);
    let company = company(&fields);
    let one = |document: Option<ReceivedDocument>| document.map_or(Value::Null, shown);
    match function {
        "listSince" => list_since_with(&list_request(change), options).map(page_shown),
        "getByNsu" => {
            let nsu = plain(&fields, "nsu");
            get_by_nsu_with(&GetByNsuRequest { company, nsu }, options).map(one)
        }
        _ => {
            let key = plain(&fields, "key");
            get_by_key_with(&GetByKeyRequest { company, key }, options).map(one)
        }
    }
}

fn page_shown(page: ReceivedInvoicePage) -> Value {
    json!({
        "documents": page.documents.into_iter().map(shown).collect::<Vec<_>>(),
        "lastNsu": page.last_nsu, "maxNsu": page.max_nsu, "hasMore": page.has_more,
    })
}

fn shown(document: ReceivedDocument) -> Value {
    let kind = match document.r#type {
        DocumentType::Invoice => "invoice",
        DocumentType::InvoiceSummary => "invoiceSummary",
        DocumentType::Event => "event",
        DocumentType::EventSummary => "eventSummary",
        DocumentType::Other => "other",
        DocumentType::Unreadable => "unreadable",
    };
    let invoice = document.invoice.map(|invoice| {
        let status = invoice.status.map(|status| match status {
            InvoiceStatus::Authorized => "authorized",
            InvoiceStatus::Denied => "denied",
            InvoiceStatus::Cancelled => "cancelled",
        });
        json!({
            "issuerTaxId": invoice.issuer_tax_id, "issuerName": invoice.issuer_name,
            "issuedAt": invoice.issued_at, "total": invoice.total, "status": status,
        })
    });
    let event = document.event.map(|event| {
        json!({
            "code": event.code, "sequence": event.sequence, "description": event.description,
            "occurredAt": event.occurred_at, "protocol": event.protocol,
        })
    });
    json!({
        "nsu": document.nsu, "schema": document.schema, "type": kind, "xml": document.xml,
        "key": document.key, "invoice": invoice, "event": event,
    })
}

/// The text of a reply or document.
pub fn made(recipe: &Value) -> String {
    let name = recipe["text"].as_str().unwrap();
    let mut text = CASES["texts"][name].as_str().unwrap_or(name).to_owned();
    for change in recipe["replace"].as_array().into_iter().flatten() {
        let [from, to] = [&change[0], &change[1]].map(|part| part.as_str().unwrap());
        assert!(text.contains(from), "the text has no {from}");
        text = text.replacen(from, to, 1);
    }
    if let Some(fill) = recipe["fill"].as_array() {
        let times = usize::try_from(fill[2].as_u64().unwrap()).unwrap();
        let more = fill[1].as_str().unwrap().repeat(times);
        text = text.replacen(fill[0].as_str().unwrap(), &more, 1);
    }
    let size = usize::try_from(recipe["padTo"].as_u64().unwrap_or(0)).unwrap();
    let missing = size.saturating_sub(text.len());
    text + &" ".repeat(missing)
}

pub fn gzipped(text: &[u8]) -> Vec<u8> {
    let mut writer = GzEncoder::new(Vec::new(), Compression::default());
    writer.write_all(text).unwrap();
    writer.finish().unwrap()
}

/// The mark of a name in a text of the cases.
pub fn mark(name: &str) -> String {
    ["{", name, "}"].concat()
}

/// The body of a reply, with its documents.
pub fn body_of(recipe: &Value) -> String {
    let mut documents = String::new();
    for document in recipe["documents"].as_array().into_iter().flatten() {
        let content = document["content"].as_str().map_or_else(
            || STANDARD.encode(gzipped(made(document).as_bytes())),
            str::to_owned,
        );
        let attribute = |name, given: &str, default: &str| match document.get(given) {
            Some(Value::Null) => String::new(),
            value => {
                let value = value.map_or(default, |value| value.as_str().unwrap());
                format!(" {name}=\"{value}\"")
            }
        };
        let nsu = attribute("NSU", "nsu", "000000000000007");
        let schema = attribute("schema", "schema", "x_v1.01.xsd");
        write!(documents, "<docZip{nsu}{schema}>{content}</docZip>").unwrap();
    }
    made(recipe).replace(&mark("documents"), &documents)
}

/// The expected result, with the text of each document in the place of `sent`.
pub fn returned(recipe: &Value, wanted: &Value) -> Value {
    let mut wanted = wanted.clone();
    let fill = |(at, document): (usize, &mut Value)| {
        if document["xml"] == "sent" {
            document["xml"] = made(&recipe["documents"][at]).into();
        }
    };
    if let Some(documents) = wanted.get_mut("documents").and_then(Value::as_array_mut) {
        documents.iter_mut().enumerate().for_each(fill);
    } else if wanted.is_object() {
        fill((0, &mut wanted));
    }
    wanted
}

/// The texts that no error shows: those of the cases, and a line of each key and certificate.
pub fn secrets() -> Vec<&'static str> {
    let pems = [
        "companyKey",
        "strangerKey",
        "weakKey",
        "company",
        "stranger",
    ];
    let lines = pems.map(|name| INVENTED.pems[name].lines().nth(1).unwrap());
    let texts = list("secrets").iter().map(|text| text.as_str().unwrap());
    texts.chain(lines).collect()
}

pub fn no_secret(shown: &str) -> Result<(), String> {
    let mut all = secrets().into_iter();
    all.find(|secret| shown.contains(secret))
        .map_or(Ok(()), |secret| Err(format!("{shown} shows {secret}")))
}

/// Compares an error with the one of a case, and looks for secrets in it (`receivedInvoice.R10`).
pub fn compared(error: &ApiError, wanted: &Value) -> Result<(), String> {
    let list = |name: &str| wanted[name].as_array().cloned().unwrap_or_default();
    let said = |text: &Value| error.message.contains(text.as_str().unwrap());
    let same = error.kind.as_str() == wanted["kind"]
        && (wanted["rule"].is_null() || error.rule == wanted["rule"])
        && json!(error.field) == wanted["field"]
        && json!(error.retry_after.map(|wait| wait.as_secs())) == wanted["retryAfter"]
        && list("says").iter().all(said)
        && !list("saysNot").iter().any(said)
        && std::error::Error::source(error).is_none();
    if !same {
        return Err(format!("{error:?}, not {wanted}"));
    }
    no_secret(&format!("{error} {error:?} {error:#?}"))
}

/// An error of a rule, as the cases write it.
pub fn ruled(kind: &str, rule: &str, field: Option<&str>) -> Value {
    json!({"kind": kind, "rule": rule, "field": field})
}
