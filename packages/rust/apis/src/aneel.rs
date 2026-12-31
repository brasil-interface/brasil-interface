//! ANEEL Dados Abertos CKAN v3 client (`aneel.R1`-`aneel.R9`).

use std::fmt::Write as _;

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, calendar, text};

const FLAGS_FN: &str = "aneel.listTariffFlags";
const DATASETS_FN: &str = "aneel.searchDatasets";
const BASE_URL: &str = "https://dadosabertos.aneel.gov.br";
const RESOURCE_ID: &str = "0591b8f6-fe54-437b-b72b-1aa2efd46e42";
const FLAG_PAGE_SIZE: i64 = 50;
const DATASET_PAGE_SIZE: i64 = 20;
const MAX_PAGE: i64 = 1_000_000;
const ISO: &str = "yyyy-mm-dd";

/// One activated electricity tariff flag record (`aneel.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TariffFlag {
    /// Record id (`_id`).
    pub id: i64,
    /// Dataset generation ISO date (`DatGeracaoConjuntoDados`).
    pub generated_date: String,
    /// Competence ISO date (`DatCompetencia`).
    pub competence_date: String,
    /// Activated flag name (`NomBandeiraAcionada`).
    pub flag_name: String,
    /// Raw additional value text (`VlrAdicionalBandeira`), verbatim.
    pub additional_value: String,
}

/// One page of tariff flags (`aneel.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TariffFlagPage {
    /// Records returned on this page.
    pub items: Vec<TariffFlag>,
    /// True when more records exist after this page.
    pub has_more: bool,
}

/// Search input record for [`search_datasets`] (`aneel.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AneelDatasetSearchQuery {
    /// Search text (trimmed, 1..=256 code points before trim).
    pub query: String,
    /// Optional 1-based page number (`None` defaults to `1`).
    pub page: Option<i64>,
}

/// One public ANEEL dataset summary (`aneel.R6`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AneelDatasetSummary {
    /// Dataset UUID (`id`).
    pub id: String,
    /// Dataset slug (`name`).
    pub name: String,
    /// Dataset title (`title`).
    pub title: String,
    /// Optional description (`notes`).
    pub notes: Option<String>,
    /// Optional organization title (`organization.title`).
    pub organization: Option<String>,
    /// Number of resources (`num_resources`).
    pub resource_count: i64,
    /// Optional last-modified timestamp (`metadata_modified`).
    pub modified_at: Option<String>,
    /// Optional license title (`license_title`).
    pub license_title: Option<String>,
}

/// One page of dataset summaries (`aneel.R6`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AneelDatasetPage {
    /// Summaries returned on this page.
    pub items: Vec<AneelDatasetSummary>,
    /// True when more datasets exist after this page.
    pub has_more: bool,
}

#[derive(Deserialize)]
struct Envelope {
    success: Box<RawValue>,
    result: Box<RawValue>,
}

#[derive(Deserialize)]
struct FlagsResult {
    total: Box<RawValue>,
    records: Vec<RawFlag>,
}

#[derive(Deserialize)]
struct RawFlag {
    #[serde(rename = "_id")]
    id: Box<RawValue>,
    #[serde(rename = "DatGeracaoConjuntoDados")]
    generated_date: String,
    #[serde(rename = "DatCompetencia")]
    competence_date: String,
    #[serde(rename = "NomBandeiraAcionada")]
    flag_name: String,
    #[serde(rename = "VlrAdicionalBandeira")]
    additional_value: String,
}

#[derive(Deserialize)]
struct DatasetsResult {
    count: Box<RawValue>,
    results: Vec<RawDataset>,
}

#[derive(Deserialize)]
struct RawOrg {
    title: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawDataset {
    id: String,
    name: String,
    title: String,
    notes: Box<RawValue>,
    organization: Box<RawValue>,
    #[serde(rename = "num_resources")]
    resource_count: Box<RawValue>,
    #[serde(rename = "metadata_modified")]
    modified_at: Box<RawValue>,
    #[serde(rename = "license_title")]
    license_title: Box<RawValue>,
}

fn check_page(fn_name: &'static str, page: i64) -> Result<i64, ApiError> {
    if !(1..=MAX_PAGE).contains(&page) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            fn_name,
            "page",
            "aneel.R1",
            "page must be an integer from 1 to 1000000",
        ));
    }
    Ok(page)
}

fn query_text_of(value: &str) -> Result<&str, ApiError> {
    let refused = |message| {
        ApiError::refused(
            ApiErrorKind::InvalidArgument,
            DATASETS_FN,
            "query",
            "aneel.R4",
            message,
        )
    };
    if !text::within_cap(value) {
        return Err(refused("query is over 256 code points"));
    }
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(refused("query is empty"));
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

fn decode_envelope<T: for<'de> Deserialize<'de>>(
    client: &Client,
    body: &str,
) -> Result<T, ApiError> {
    let env: Envelope = client.read(body)?;
    if env.success.get() != "true" {
        return Err(client.error(ApiErrorKind::Upstream, "CKAN success is not true"));
    }
    client.read(env.result.get())
}

fn org_title(client: &Client, raw: &RawValue) -> Result<Option<String>, ApiError> {
    if raw.get() == "null" {
        return Ok(None);
    }
    let org: RawOrg = client.read(raw.get())?;
    text::optional_text(client, &org.title)
}

/// Lists one page of ANEEL activated electricity tariff flags (50 records per page).
///
/// # Errors
///
/// `InvalidArgument` for `page` outside `1..=1_000_000`, or the error kinds of C-ERR-2.
pub fn list_tariff_flags(page: i64) -> Result<TariffFlagPage, ApiError> {
    list_tariff_flags_with(page, ClientOptions::default())
}

/// [`list_tariff_flags`] with options.
///
/// # Errors
///
/// As [`list_tariff_flags`], and `InvalidArgument` for a bad option (checked first).
pub fn list_tariff_flags_with(
    page: i64,
    options: ClientOptions,
) -> Result<TariffFlagPage, ApiError> {
    let client = Client::new(FLAGS_FN, BASE_URL, options)?;
    let valid_page = check_page(FLAGS_FN, page)?;
    let offset = (valid_page - 1) * FLAG_PAGE_SIZE;
    let path = format!(
        "/api/3/action/datastore_search?resource_id={RESOURCE_ID}&limit={FLAG_PAGE_SIZE}&offset={offset}"
    );
    let body = client.get_body_or_404(&path, None, "aneel.R7")?;
    let result: FlagsResult = decode_envelope(&client, &body)?;
    let total = text::whole(&client, &result.total)?;
    let mut items = Vec::with_capacity(result.records.len());
    for row in result.records {
        if calendar::parse(ISO, &row.generated_date).is_none()
            || calendar::parse(ISO, &row.competence_date).is_none()
        {
            return Err(client.error(ApiErrorKind::Upstream, "invalid ISO date in tariff flag"));
        }
        items.push(TariffFlag {
            id: text::whole(&client, &row.id)?,
            generated_date: row.generated_date,
            competence_date: row.competence_date,
            flag_name: row.flag_name,
            additional_value: row.additional_value,
        });
    }
    let count = i64::try_from(items.len()).unwrap_or(i64::MAX);
    Ok(TariffFlagPage {
        items,
        has_more: offset.saturating_add(count) < total,
    })
}

/// Searches public ANEEL datasets by text (20 results per page).
///
/// # Errors
///
/// `InvalidArgument` for bad query text or `page`, or the error kinds of C-ERR-2.
pub fn search_datasets(query: &AneelDatasetSearchQuery) -> Result<AneelDatasetPage, ApiError> {
    search_datasets_with(query, ClientOptions::default())
}

/// [`search_datasets`] with options.
///
/// # Errors
///
/// As [`search_datasets`], and `InvalidArgument` for a bad option (checked first).
pub fn search_datasets_with(
    query: &AneelDatasetSearchQuery,
    options: ClientOptions,
) -> Result<AneelDatasetPage, ApiError> {
    let client = Client::new(DATASETS_FN, BASE_URL, options)?;
    let trimmed = query_text_of(&query.query)?;
    let page = match query.page {
        None => 1,
        Some(p) => check_page(DATASETS_FN, p)?,
    };
    let start = (page - 1) * DATASET_PAGE_SIZE;
    let path = format!(
        "/api/3/action/package_search?q={}&rows={DATASET_PAGE_SIZE}&start={start}",
        encode_value(trimmed)
    );
    let body = client.get_body_or_404(&path, None, "aneel.R7")?;
    let result: DatasetsResult = decode_envelope(&client, &body)?;
    let total = text::whole(&client, &result.count)?;
    let mut items = Vec::with_capacity(result.results.len());
    for row in result.results {
        items.push(AneelDatasetSummary {
            id: row.id,
            name: row.name,
            title: row.title,
            notes: text::optional_text(&client, &row.notes)?,
            organization: org_title(&client, &row.organization)?,
            resource_count: text::whole(&client, &row.resource_count)?,
            modified_at: text::optional_text(&client, &row.modified_at)?,
            license_title: text::optional_text(&client, &row.license_title)?,
        });
    }
    let count = i64::try_from(items.len()).unwrap_or(i64::MAX);
    Ok(AneelDatasetPage {
        items,
        has_more: start.saturating_add(count) < total,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_page_and_query_before_network() {
        assert_eq!(check_page(FLAGS_FN, 1).unwrap(), 1);
        assert_eq!(
            check_page(FLAGS_FN, 0).unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
        assert_eq!(
            check_page(FLAGS_FN, 1_000_001).unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
        assert_eq!(query_text_of("  energia  ").unwrap(), "energia");
        assert_eq!(
            query_text_of("   ").unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
        assert_eq!(
            query_text_of(&"x".repeat(257)).unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
    }

    #[test]
    fn encodes_rfc3986_values() {
        assert_eq!(encode_value("A-._~"), "A-._~");
        assert_eq!(encode_value("tarifa elétrica"), "tarifa%20el%C3%A9trica");
    }

    #[test]
    fn rejects_bad_envelope_and_org() {
        let client = Client::new(FLAGS_FN, BASE_URL, ClientOptions::default()).unwrap();
        let err = decode_envelope::<FlagsResult>(&client, r#"{"success":false,"result":{}}"#)
            .err()
            .unwrap();
        assert_eq!(err.kind, ApiErrorKind::Upstream);
        let null_org: Box<RawValue> = serde_json::from_str("null").unwrap();
        assert_eq!(org_title(&client, &null_org).unwrap(), None);
        let bad_org: Box<RawValue> = serde_json::from_str(r#"{"title":5}"#).unwrap();
        assert_eq!(
            org_title(&client, &bad_org).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
    }
}
