//! BNDES Dados Abertos CKAN v3 catalog client (`bndes.R1`-`bndes.R8`).

use std::fmt::Write as _;

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, text};

const FN_SEARCH: &str = "bndes.searchDatasets";
const FN_GET: &str = "bndes.getDataset";
const BASE_URL: &str = "https://dadosabertos.bndes.gov.br";
const PAGE_SIZE: i64 = 20;
const MAX_WHOLE: i64 = (1_i64 << 53) - 1;
const MAX_PAGE: i64 = MAX_WHOLE / PAGE_SIZE;

/// Search parameters for BNDES CKAN datasets (`bndes.R1`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BndesDatasetSearchQuery {
    /// Search text, non-empty after trimming, at most 256 code points before trimming.
    pub query: String,
    /// Optional 1-based page number; defaults to `1`.
    pub page: Option<i64>,
}

/// One dataset summary returned by [`search_datasets`] (`bndes.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BndesDatasetSummary {
    /// CKAN dataset id.
    pub id: String,
    /// CKAN dataset slug name.
    pub name: String,
    /// Display title.
    pub title: String,
    /// Optional description.
    pub notes: Option<String>,
    /// Optional dataset page link (`""` mapped to `None`).
    pub link: Option<String>,
    /// Optional organization title.
    pub organization: Option<String>,
    /// Optional last-modified timestamp string.
    pub modified_at: Option<String>,
    /// Number of resources attached to the dataset.
    pub resource_count: i64,
}

/// One page of dataset search results (`bndes.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BndesDatasetPage {
    /// Datasets on this page.
    pub items: Vec<BndesDatasetSummary>,
    /// Whether more results follow this page.
    pub has_more: bool,
}

/// One resource inside a [`BndesDataset`] (`bndes.R5`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BndesDatasetResource {
    /// CKAN resource id.
    pub id: String,
    /// Resource name.
    pub name: String,
    /// Resource format (e.g. `CSV`, `PDF`).
    pub format: String,
    /// Optional resource link (`""` mapped to `None`).
    pub resource_link: Option<String>,
    /// Optional description.
    pub description: Option<String>,
    /// Optional file size in bytes.
    pub size: Option<i64>,
    /// Optional last-modified timestamp string.
    pub last_modified: Option<String>,
}

/// Full dataset metadata returned by [`get_dataset`] (`bndes.R5`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BndesDataset {
    /// CKAN dataset id.
    pub id: String,
    /// CKAN dataset slug name.
    pub name: String,
    /// Display title.
    pub title: String,
    /// Optional description.
    pub notes: Option<String>,
    /// Optional dataset page link (`""` mapped to `None`).
    pub link: Option<String>,
    /// Optional organization title.
    pub organization: Option<String>,
    /// Optional license title.
    pub license_title: Option<String>,
    /// Optional last-modified timestamp string.
    pub modified_at: Option<String>,
    /// Tag names.
    pub tags: Vec<String>,
    /// Attached resources.
    pub resources: Vec<BndesDatasetResource>,
}

#[derive(Deserialize)]
struct Envelope {
    success: bool,
    result: Box<RawValue>,
}

#[derive(Deserialize)]
struct SearchResult {
    count: Box<RawValue>,
    results: Vec<RawSummary>,
}

#[derive(Deserialize)]
struct RawSummary {
    id: String,
    name: String,
    title: String,
    notes: Box<RawValue>,
    url: Box<RawValue>,
    organization: Box<RawValue>,
    metadata_modified: Box<RawValue>,
    num_resources: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawOrg {
    title: String,
}

#[derive(Deserialize)]
struct RawTag {
    name: String,
}

#[derive(Deserialize)]
struct RawResource {
    id: String,
    name: String,
    format: String,
    url: Box<RawValue>,
    description: Box<RawValue>,
    size: Box<RawValue>,
    last_modified: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawDataset {
    id: String,
    name: String,
    title: String,
    notes: Box<RawValue>,
    url: Box<RawValue>,
    organization: Box<RawValue>,
    license_title: Box<RawValue>,
    metadata_modified: Box<RawValue>,
    tags: Vec<RawTag>,
    resources: Vec<RawResource>,
}

fn clean_text<'a>(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    value: &'a str,
) -> Result<&'a str, ApiError> {
    if !text::within_cap(value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            field,
            rule,
            "value has more than 256 code points",
        ));
    }
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            field,
            rule,
            "value is empty",
        ));
    }
    Ok(trimmed)
}

fn encode_value(value: &str) -> String {
    let mut out = String::new();
    for byte in value.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_' | b'~') {
            out.push(char::from(byte));
        } else {
            let _ = write!(out, "%{byte:02X}");
        }
    }
    out
}

fn opt_str(client: &Client, raw: &RawValue, blank_none: bool) -> Result<Option<String>, ApiError> {
    let value = text::optional_text(client, raw)?;
    Ok(value.filter(|s| !(blank_none && s.is_empty())))
}

fn org_title(client: &Client, raw: &RawValue) -> Result<Option<String>, ApiError> {
    if raw.get() == "null" {
        return Ok(None);
    }
    let org: RawOrg = client.read(raw.get())?;
    Ok(Some(org.title))
}

fn whole_non_neg(client: &Client, raw: &RawValue) -> Result<i64, ApiError> {
    text::whole(client, raw)
}

fn opt_whole(client: &Client, raw: &RawValue) -> Result<Option<i64>, ApiError> {
    text::optional_whole(client, raw)
}

fn envelope_result(client: &Client, body: &str) -> Result<Box<RawValue>, ApiError> {
    let env: Envelope = client.read(body)?;
    if !env.success || !env.result.get().trim_start().starts_with('{') {
        return Err(client.error(ApiErrorKind::Upstream, "unexpected CKAN envelope"));
    }
    Ok(env.result)
}

/// Search public datasets in the BNDES CKAN v3 catalog with fixed page size 20.
///
/// # Errors
///
/// Returns `InvalidArgument` for invalid query or page values, `NotFound` on HTTP 404, or the
/// standard `C-ERR-2` error kinds.
pub fn search_datasets(query: &BndesDatasetSearchQuery) -> Result<BndesDatasetPage, ApiError> {
    search_datasets_with(query, ClientOptions::default())
}

/// [`search_datasets`] with client options checked first (`bndes.R8`).
///
/// # Errors
///
/// As [`search_datasets`], plus `InvalidArgument` for bad options.
pub fn search_datasets_with(
    query: &BndesDatasetSearchQuery,
    options: ClientOptions,
) -> Result<BndesDatasetPage, ApiError> {
    let client = Client::new(FN_SEARCH, BASE_URL, options)?;
    let text = clean_text(FN_SEARCH, "query", "bndes.R1", &query.query)?;
    let page = query.page.unwrap_or(1);
    if !(1..=MAX_PAGE).contains(&page) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_SEARCH,
            "page",
            "bndes.R1",
            "page must be between 1 and 450359962737049",
        ));
    }
    let start = (page - 1) * PAGE_SIZE;
    let path = format!(
        "/api/3/action/package_search?q={}&rows={PAGE_SIZE}&start={start}",
        encode_value(text)
    );
    let body = client.get_body_or_404(&path, None, "C-ERR-2")?;
    let result = envelope_result(&client, &body)?;
    let parsed: SearchResult = client.read(result.get())?;
    let count = whole_non_neg(&client, &parsed.count)?;
    let mut items = Vec::with_capacity(parsed.results.len());
    for row in parsed.results {
        items.push(BndesDatasetSummary {
            id: row.id,
            name: row.name,
            title: row.title,
            notes: opt_str(&client, &row.notes, false)?,
            link: opt_str(&client, &row.url, true)?,
            organization: org_title(&client, &row.organization)?,
            modified_at: opt_str(&client, &row.metadata_modified, false)?,
            resource_count: whole_non_neg(&client, &row.num_resources)?,
        });
    }
    let len = i64::try_from(items.len()).unwrap_or(i64::MAX);
    Ok(BndesDatasetPage {
        items,
        has_more: start + len < count,
    })
}

/// Fetch metadata and resources for a BNDES dataset by slug or UUID (`None` on HTTP 404).
///
/// # Errors
///
/// Returns `InvalidArgument` for an empty or over-cap `name`, or standard `C-ERR-2` error kinds.
pub fn get_dataset(name: &str) -> Result<Option<BndesDataset>, ApiError> {
    get_dataset_with(name, ClientOptions::default())
}

/// [`get_dataset`] with client options checked first (`bndes.R8`).
///
/// # Errors
///
/// As [`get_dataset`], plus `InvalidArgument` for bad options.
pub fn get_dataset_with(
    name: &str,
    options: ClientOptions,
) -> Result<Option<BndesDataset>, ApiError> {
    let client = Client::new(FN_GET, BASE_URL, options)?;
    let cleaned = clean_text(FN_GET, "name", "bndes.R2", name)?;
    let path = format!("/api/3/action/package_show?id={}", encode_value(cleaned));
    let reply = client.get(&path, None)?;
    if reply.not_found {
        return Ok(None);
    }
    let result = envelope_result(&client, &reply.body)?;
    let raw: RawDataset = client.read(result.get())?;
    let tags = raw.tags.into_iter().map(|t| t.name).collect();
    let mut resources = Vec::with_capacity(raw.resources.len());
    for res in raw.resources {
        resources.push(BndesDatasetResource {
            id: res.id,
            name: res.name,
            format: res.format,
            resource_link: opt_str(&client, &res.url, true)?,
            description: opt_str(&client, &res.description, false)?,
            size: opt_whole(&client, &res.size)?,
            last_modified: opt_str(&client, &res.last_modified, false)?,
        });
    }
    Ok(Some(BndesDataset {
        id: raw.id,
        name: raw.name,
        title: raw.title,
        notes: opt_str(&client, &raw.notes, false)?,
        link: opt_str(&client, &raw.url, true)?,
        organization: org_title(&client, &raw.organization)?,
        license_title: opt_str(&client, &raw.license_title, false)?,
        modified_at: opt_str(&client, &raw.metadata_modified, false)?,
        tags,
        resources,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_rfc3986_and_checks_text() {
        assert_eq!(encode_value("a b-._~"), "a%20b-._~");
        assert_eq!(
            clean_text(FN_GET, "name", "bndes.R2", "  ok ").unwrap(),
            "ok"
        );
        assert_eq!(
            clean_text(FN_GET, "name", "bndes.R2", "").unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
        let long = "x".repeat(257);
        assert_eq!(
            clean_text(FN_GET, "name", "bndes.R2", &long)
                .unwrap_err()
                .kind,
            ApiErrorKind::InvalidArgument
        );
    }

    #[test]
    fn parses_envelopes_and_rejects_bad_shapes() {
        let client = Client::new(FN_SEARCH, BASE_URL, ClientOptions::default()).unwrap();
        assert_eq!(
            envelope_result(&client, r#"{"success":false,"result":{}}"#)
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
        assert_eq!(
            envelope_result(&client, r#"{"success":true,"result":[]}"#)
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
        let raw_null = RawValue::from_string("null".to_owned()).unwrap();
        assert_eq!(org_title(&client, &raw_null).unwrap(), None);
        assert_eq!(opt_str(&client, &raw_null, true).unwrap(), None);
        let raw_empty = RawValue::from_string(r#""""#.to_owned()).unwrap();
        assert_eq!(opt_str(&client, &raw_empty, true).unwrap(), None);
        let raw_org = RawValue::from_string(r#"{"title":"BNDES"}"#.to_owned()).unwrap();
        assert_eq!(
            org_title(&client, &raw_org).unwrap(),
            Some("BNDES".to_owned())
        );
        let bad_org = RawValue::from_string("123".to_owned()).unwrap();
        assert_eq!(
            org_title(&client, &bad_org).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }
}
