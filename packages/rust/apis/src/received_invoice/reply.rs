//! The reply of the service, or its error (`receivedInvoice.R5`, `receivedInvoice.R6`).

use std::time::Duration;

use roxmltree::Node;

use super::document::{NFE, XML_SPACES, document_of, text_at};
use super::types::ReceivedDocument;
use super::xml::{at, children, parse};
use super::{Query, WSDL, is_nsu};
use crate::text::is_digits;
use crate::{ApiError, ApiErrorKind};

const SOAP: &str = "http://schemas.xmlsoap.org/soap/envelope/";
const PAGE_SIZE: usize = 50;
/// The most `<` that are read in a reply (`receivedInvoice.R5`).
const MAX_TAGS: usize = 1000;
const HOUR: Duration = Duration::from_hours(1);
const RULE: &str = "receivedInvoice.R6";

/// A `retDistDFeInt` with an answer. A 137 or 217 has no documents.
pub struct Answer {
    pub documents: Vec<ReceivedDocument>,
    pub last_nsu: Option<String>,
    pub max_nsu: Option<String>,
}

pub fn read(query: Query, text: &str) -> Result<Answer, ApiError> {
    let bad = || bad_shape(query);
    let tree = parse(text, MAX_TAGS).ok_or_else(bad)?;
    let root = Some(tree.root_element()).filter(|root| root.has_tag_name((SOAP, "Envelope")));
    let result = ["nfeDistDFeInteresseResponse", "nfeDistDFeInteresseResult"];
    let body = at(at(root, SOAP, &["Body"]), WSDL, &result);
    let found = at(body, NFE, &["retDistDFeInt"]).ok_or_else(bad)?;
    let status = text_at(Some(found), &["cStat"])
        .filter(|status| is_digits(status, 3))
        .ok_or_else(bad)?;
    // It counts whatever else is wrong: the caller must wait.
    if status == "656" {
        return Err(too_many(query, found));
    }
    let twice = |name| children(found, NFE, name).nth(1).is_some();
    if ["ultNSU", "maxNSU", "loteDistDFeInt"]
        .into_iter()
        .any(twice)
    {
        return Err(bad());
    }
    let documents = match (status.as_str(), query) {
        ("138", _) => documents_of(query, found).ok_or_else(bad)?,
        // A list has no "none", and it sends no key, so a 217 there is no answer to it.
        ("137", _) | ("217", Query::Nsu | Query::Key) => Vec::new(),
        _ => return Err(refusal(query, &status)),
    };
    Ok(Answer {
        documents,
        last_nsu: position_at(found, "ultNSU"),
        max_nsu: position_at(found, "maxNSU"),
    })
}

/// The documents of a 138, or none when there is not one, or more than the query can have.
fn documents_of(query: Query, found: Node<'_, '_>) -> Option<Vec<ReceivedDocument>> {
    let batch = at(Some(found), NFE, &["loteDistDFeInt"])?;
    let most = if query == Query::Since { PAGE_SIZE } else { 1 };
    let count = children(batch, NFE, "docZip").count();
    (1..=most)
        .contains(&count)
        .then(|| children(batch, NFE, "docZip").map(document_of).collect())
}

/// An NSU of the reply without the XML spaces around it.
fn position_at(found: Node<'_, '_>, name: &'static str) -> Option<String> {
    let text = text_at(Some(found), &[name])?;
    let nsu = text.trim_matches(XML_SPACES);
    is_nsu(nsu).then(|| nsu.to_owned())
}

/// The error of a reply that is no answer.
pub fn bad_shape(query: Query) -> ApiError {
    let message = "the reply does not have the expected shape";
    failure(ApiErrorKind::Upstream, query, message)
}

pub fn failure(kind: ApiErrorKind, query: Query, message: impl Into<String>) -> ApiError {
    ApiError::new(kind, query.function(), RULE, message)
}

/// The error of a 656. A caller of `list_since` who lost the position starts again from the one it has (NT 2014.002,
/// 3.11.4.1).
fn too_many(query: Query, found: Node<'_, '_>) -> ApiError {
    let last = position_at(found, "ultNSU").filter(|_| query == Query::Since);
    let position = last.map_or_else(String::new, |last| format!("; the last NSU is {last}"));
    let message = format!("cStat 656: too many queries, wait one hour{position}");
    ApiError {
        retry_after: Some(HOUR),
        ..failure(ApiErrorKind::RateLimited, query, message)
    }
}

/// The error of a `cStat`, in our own words: those of the server may quote the request. A code about an argument that
/// the function does not have is no answer to it.
fn refusal(query: Query, status: &str) -> ApiError {
    let input = ApiErrorKind::InvalidInput;
    let field = Some(query.field());
    let (kind, field, what) = match (status, query) {
        ("280" | "281" | "282" | "283" | "284" | "285" | "286" | "472" | "473" | "593", _) => {
            (ApiErrorKind::Auth, None, "the certificate was refused")
        }
        ("489" | "490", _) => (input, Some("taxId"), "the taxId was refused"),
        ("589", Query::Since | Query::Nsu) => (input, field, "the NSU is over the last one"),
        (
            "236" | "614" | "615" | "616" | "617" | "618" | "619" | "632" | "640" | "641" | "653"
            | "654",
            Query::Key,
        ) => (input, field, "no invoice is given for this key"),
        _ => (ApiErrorKind::Upstream, None, "the query was refused"),
    };
    ApiError {
        field,
        ..failure(kind, query, format!("cStat {status}: {what}"))
    }
}
