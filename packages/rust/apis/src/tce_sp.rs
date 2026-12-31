//! TCE-SP Transparência API: municipalities and monthly revenues (`tceSp.R1`-`tceSp.R8`).
//!
//! Municipal expenses are excluded (`PESSOA FÍSICA` PII and size; DEC-680).
//! Monetary `amount` (`vl_arrecadacao`) stays verbatim in Brazilian format (e.g. `"3.792,38"`),
//! without numeric conversion (DEC-681).

use serde::Deserialize;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions};

const BASE_URL: &str = "https://transparencia.tce.sp.gov.br";
const RULE_QUERY: &str = "tceSp.R2";
const MAX_CODE_POINTS: usize = 256;
const YEAR_MIN: i64 = 2014;
const YEAR_MAX: i64 = 2100;
const MONTH_MIN: i64 = 1;
const MONTH_MAX: i64 = 12;

/// A São Paulo municipality audited by TCE-SP (`tceSp.R3`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct TceSpMunicipality {
    /// URL slug used in revenue queries.
    #[serde(rename(deserialize = "municipio"))]
    pub slug: String,
    /// Display name.
    #[serde(rename(deserialize = "municipio_extenso"))]
    pub name: String,
}

/// Input record for [`list_revenues`] (`tceSp.R2`, DEC-682).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RevenueQuery {
    /// Municipality slug (trimmed, ASCII-lowercased, `^[a-z0-9]+(-[a-z0-9]+)*$`).
    pub municipality: String,
    /// Fiscal year (`2014..=2100`).
    pub year: i64,
    /// Calendar month (`1..=12`).
    pub month: i64,
}

/// One monthly municipal revenue row from TCE-SP (`tceSp.R4`).
///
/// `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion
/// (DEC-681).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct Revenue {
    /// Municipal agency (`orgao`).
    #[serde(rename(deserialize = "orgao"))]
    pub agency: String,
    /// Month label in Portuguese (`mes`).
    #[serde(rename(deserialize = "mes"))]
    pub month: String,
    /// Resource source (`ds_fonte_recurso`).
    #[serde(rename(deserialize = "ds_fonte_recurso"))]
    pub source: String,
    /// Fixed application code and description (`ds_cd_aplicacao_fixo`).
    #[serde(rename(deserialize = "ds_cd_aplicacao_fixo"))]
    pub application: String,
    /// Revenue heading (`ds_alinea`), preserved verbatim.
    #[serde(rename(deserialize = "ds_alinea"))]
    pub heading: String,
    /// Revenue subheading (`ds_subalinea`), often `""`.
    #[serde(rename(deserialize = "ds_subalinea"))]
    pub subheading: String,
    /// Collected amount verbatim in Brazilian format (`vl_arrecadacao`).
    #[serde(rename(deserialize = "vl_arrecadacao"))]
    pub amount: String,
}

fn valid_slug(slug: &str) -> bool {
    if slug.is_empty() {
        return false;
    }
    slug.split('-').all(|part| {
        !part.is_empty()
            && part
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
    })
}

fn validate_municipality(function: &'static str, raw: &str) -> Result<String, ApiError> {
    if raw.chars().count() > MAX_CODE_POINTS {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "municipality",
            RULE_QUERY,
            "municipality exceeds 256 code points",
        ));
    }
    let slug = raw.trim().to_ascii_lowercase();
    if !valid_slug(&slug) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "municipality",
            RULE_QUERY,
            "municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$",
        ));
    }
    Ok(slug)
}

fn validate_range(
    function: &'static str,
    value: i64,
    field: &'static str,
    lo: i64,
    hi: i64,
) -> Result<i64, ApiError> {
    if !(lo..=hi).contains(&value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            field,
            RULE_QUERY,
            "value is out of range",
        ));
    }
    Ok(value)
}

/// Lists São Paulo municipalities audited by TCE-SP, sorted ascending by `slug` (`tceSp.R3`).
///
/// # Errors
///
/// Returns [`ApiError`] on invalid options or HTTP/shape failures (`C-ERR-2`).
pub fn list_municipalities() -> Result<Vec<TceSpMunicipality>, ApiError> {
    list_municipalities_with(ClientOptions::default())
}

/// Lists São Paulo municipalities audited by TCE-SP with custom client options (`tceSp.R3`).
///
/// # Errors
///
/// Returns [`ApiError`] on invalid options or HTTP/shape failures (`C-ERR-2`).
pub fn list_municipalities_with(
    options: ClientOptions,
) -> Result<Vec<TceSpMunicipality>, ApiError> {
    let function = "tceSp.listMunicipalities";
    let client = Client::new(function, BASE_URL, options)?;
    let body = client.get_body("/api/json/municipios", None)?;
    let mut rows: Vec<TceSpMunicipality> = client.read(&body)?;
    rows.sort_by(|a, b| a.slug.cmp(&b.slug));
    Ok(rows)
}

/// Lists monthly revenues for a TCE-SP municipality in server order (`tceSp.R4`).
///
/// `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion.
///
/// # Errors
///
/// Returns [`ApiError`] on invalid query fields, options, or HTTP/shape failures (`C-ERR-2`).
pub fn list_revenues(query: &RevenueQuery) -> Result<Vec<Revenue>, ApiError> {
    list_revenues_with(query, ClientOptions::default())
}

/// Lists monthly revenues for a TCE-SP municipality with custom client options (`tceSp.R4`).
///
/// # Errors
///
/// Returns [`ApiError`] on invalid query fields, options, or HTTP/shape failures (`C-ERR-2`).
pub fn list_revenues_with(
    query: &RevenueQuery,
    options: ClientOptions,
) -> Result<Vec<Revenue>, ApiError> {
    let function = "tceSp.listRevenues";
    let client = Client::new(function, BASE_URL, options)?;
    let slug = validate_municipality(function, &query.municipality)?;
    let year = validate_range(function, query.year, "year", YEAR_MIN, YEAR_MAX)?;
    let month = validate_range(function, query.month, "month", MONTH_MIN, MONTH_MAX)?;
    let path = format!("/api/json/receitas/{slug}/{year}/{month}");
    let body = client.get_body(&path, None)?;
    client.read(&body)
}
