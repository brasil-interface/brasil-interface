//! Banco Central Olinda `taxaJuros` v2: home-loan monthly, daily rates, and daily periods.

use std::fmt::Write as _;

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, calendar, text};

const FN_HOME: &str = "bcbRates.listHomeLoanRates";
const FN_DAILY: &str = "bcbRates.listDailyRates";
const FN_PERIODS: &str = "bcbRates.listDailyPeriods";
const BASE_URL: &str = "https://olinda.bcb.gov.br";
const PAGE_SIZE: usize = 100;
const MAX_PAGE: i64 = 10_000_000;

/// Query parameters for [`list_home_loan_rates`] (`bcbRates.R1`-`bcbRates.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HomeLoanRatesQuery {
    /// Reference month in `YYYY-MM` format (month `01` to `12`).
    pub year_month: String,
    /// Optional exact credit modality filter.
    pub modality: Option<String>,
    /// Optional 1-based page number (`1` to `10_000_000`, default `1`).
    pub page: Option<i64>,
}

/// One monthly home-loan average rate row (`tipoModalidade = 'M'`, not a credit offer).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HomeLoanRate {
    /// Reference month in `YYYY-MM` format.
    pub year_month: String,
    /// Human-readable month label (e.g. `Out-2026`).
    pub month_label: String,
    /// Credit modality name.
    pub modality: String,
    /// Ranking position within the modality.
    pub position: i64,
    /// Financial institution name.
    pub institution: String,
    /// 8-digit institution CNPJ root.
    pub cnpj8: String,
    /// Monthly interest rate as exact plain decimal text.
    pub rate_per_month: String,
    /// Annual interest rate as exact plain decimal text.
    pub rate_per_year: String,
}

/// One page of up to 100 monthly home-loan interest rates (`bcbRates.R5`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HomeLoanRatePage {
    /// Rows returned for this page (at most 100).
    pub items: Vec<HomeLoanRate>,
    /// Whether another page exists (`$top=101` returned more than 100 rows).
    pub has_more: bool,
}

/// Query parameters for [`list_daily_rates`] (`bcbRates.R2`, `R3`, `R9`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DailyRatesQuery {
    /// Period start date in ISO format `YYYY-MM-DD`.
    pub start_date: String,
    /// Optional exact segment filter (live values are uppercase: `PESSOA FÍSICA`, `PESSOA JURÍDICA`).
    pub segment: Option<String>,
    /// Optional exact credit modality filter.
    pub modality: Option<String>,
    /// Optional 1-based page number (`1` to `10_000_000`, default `1`).
    pub page: Option<i64>,
}

/// One daily average interest rate row (`tipoModalidade = 'D'`, not a credit offer).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DailyRate {
    /// Period start date (`YYYY-MM-DD`).
    pub start_date: String,
    /// Period end date (`YYYY-MM-DD`).
    pub end_date: String,
    /// Segment (`PESSOA FÍSICA` or `PESSOA JURÍDICA`).
    pub segment: String,
    /// Credit modality name.
    pub modality: String,
    /// Ranking position within segment and modality.
    pub position: i64,
    /// Financial institution name.
    pub institution: String,
    /// 8-digit institution CNPJ root.
    pub cnpj8: String,
    /// Monthly interest rate as exact plain decimal text.
    pub rate_per_month: String,
    /// Annual interest rate as exact plain decimal text.
    pub rate_per_year: String,
}

/// One page of up to 100 daily interest rates (`bcbRates.R10`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DailyRatePage {
    /// Rows returned for this page (at most 100).
    pub items: Vec<DailyRate>,
    /// Whether another page exists (`$top=101` returned more than 100 rows).
    pub has_more: bool,
}

/// One available daily period from `ConsultaDatas` (`bcbRates.R11`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DailyPeriod {
    /// Period start date (`YYYY-MM-DD`).
    pub start_date: String,
    /// Period end date (`YYYY-MM-DD`).
    pub end_date: String,
}

#[derive(Deserialize)]
struct Reply<T> {
    value: Vec<T>,
}

#[derive(Deserialize)]
struct RawHomeLoanRow {
    #[serde(rename = "anoMes")]
    year_month: String,
    #[serde(rename = "Mes")]
    month_label: String,
    #[serde(rename = "Modalidade")]
    modality: String,
    #[serde(rename = "Posicao")]
    position: Box<RawValue>,
    #[serde(rename = "InstituicaoFinanceira")]
    institution: String,
    cnpj8: String,
    #[serde(rename = "TaxaJurosAoMes")]
    rate_per_month: Box<RawValue>,
    #[serde(rename = "TaxaJurosAoAno")]
    rate_per_year: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawDailyRow {
    #[serde(rename = "InicioPeriodo")]
    start_date: String,
    #[serde(rename = "FimPeriodo")]
    end_date: String,
    #[serde(rename = "Segmento")]
    segment: String,
    #[serde(rename = "Modalidade")]
    modality: String,
    #[serde(rename = "Posicao")]
    position: Box<RawValue>,
    #[serde(rename = "InstituicaoFinanceira")]
    institution: String,
    cnpj8: String,
    #[serde(rename = "TaxaJurosAoMes")]
    rate_per_month: Box<RawValue>,
    #[serde(rename = "TaxaJurosAoAno")]
    rate_per_year: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawPeriodRow {
    #[serde(rename = "inicioPeriodo")]
    start_date: String,
    #[serde(rename = "fimPeriodo")]
    end_date: String,
}

fn is_year_month(value: &str) -> bool {
    let [y1, y2, y3, y4, b'-', m1, m2] = value.as_bytes() else {
        return false;
    };
    let year_ok = [y1, y2, y3, y4].iter().all(|b| b.is_ascii_digit());
    let month_ok = matches!((m1, m2), (b'0', b'1'..=b'9') | (b'1', b'0'..=b'2'));
    year_ok && month_ok
}

fn check_text<'a>(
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

fn check_page(function: &'static str, page: Option<i64>) -> Result<i64, ApiError> {
    let value = page.unwrap_or(1);
    if !(1..=MAX_PAGE).contains(&value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "page",
            "bcbRates.R3",
            "page must be between 1 and 10000000",
        ));
    }
    Ok(value)
}

fn literal_of(value: &str) -> String {
    let mut out = String::new();
    for byte in value.replace('\'', "''").bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_' | b'~') {
            out.push(char::from(byte));
        } else {
            let _ = write!(out, "%{byte:02X}");
        }
    }
    out
}

/// Lists one page (up to 100 rows) of monthly home-loan average rates (not a credit offer).
///
/// # Errors
///
/// `InvalidArgument` for invalid `year_month`, `modality`, or `page` before any request.
/// Else the kinds of C-ERR-2.
pub fn list_home_loan_rates(query: &HomeLoanRatesQuery) -> Result<HomeLoanRatePage, ApiError> {
    list_home_loan_rates_with(query, ClientOptions::default())
}

/// [`list_home_loan_rates`] with options.
///
/// # Errors
///
/// As [`list_home_loan_rates`], and `InvalidArgument` for a bad option. Options are checked first.
pub fn list_home_loan_rates_with(
    query: &HomeLoanRatesQuery,
    options: ClientOptions,
) -> Result<HomeLoanRatePage, ApiError> {
    let client = Client::new(FN_HOME, BASE_URL, options)?;
    let year_month = check_text(FN_HOME, "yearMonth", "bcbRates.R1", &query.year_month)?;
    if !is_year_month(year_month) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_HOME,
            "yearMonth",
            "bcbRates.R1",
            "yearMonth must match YYYY-MM",
        ));
    }
    let modality = query
        .modality
        .as_deref()
        .map(|m| check_text(FN_HOME, "modality", "bcbRates.R2", m))
        .transpose()?;
    let page = check_page(FN_HOME, query.page)?;
    let mut filter = format!("anoMes%20eq%20%27{}%27", literal_of(year_month));
    if let Some(m) = modality {
        let _ = write!(filter, "%20and%20Modalidade%20eq%20%27{}%27", literal_of(m));
    }
    let skip = (page - 1) * i64::try_from(PAGE_SIZE).unwrap_or(100);
    let path = format!(
        "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes?$filter={filter}&$top={}&$skip={skip}&$format=json",
        PAGE_SIZE + 1
    );
    let body = client.get_body_or_404(&path, None, "bcbRates.R6")?;
    let reply: Reply<RawHomeLoanRow> = client.read(&body)?;
    let mut items = reply
        .value
        .into_iter()
        .map(|row| {
            Ok(HomeLoanRate {
                year_month: row.year_month,
                month_label: row.month_label,
                modality: row.modality,
                position: text::whole(&client, &row.position)?,
                institution: row.institution,
                cnpj8: row.cnpj8,
                rate_per_month: text::decimal(&client, &row.rate_per_month)?,
                rate_per_year: text::decimal(&client, &row.rate_per_year)?,
            })
        })
        .collect::<Result<Vec<_>, ApiError>>()?;
    let has_more = items.len() > PAGE_SIZE;
    items.truncate(PAGE_SIZE);
    Ok(HomeLoanRatePage { items, has_more })
}

/// Lists one page (up to 100 rows) of daily average interest rates (not a credit offer).
///
/// # Errors
///
/// `InvalidArgument` for invalid `start_date`, `segment`, `modality`, or `page`.
/// Else the kinds of C-ERR-2.
pub fn list_daily_rates(query: &DailyRatesQuery) -> Result<DailyRatePage, ApiError> {
    list_daily_rates_with(query, ClientOptions::default())
}

/// [`list_daily_rates`] with options.
///
/// # Errors
///
/// As [`list_daily_rates`], and `InvalidArgument` for a bad option. Options are checked first.
pub fn list_daily_rates_with(
    query: &DailyRatesQuery,
    options: ClientOptions,
) -> Result<DailyRatePage, ApiError> {
    let client = Client::new(FN_DAILY, BASE_URL, options)?;
    let start_date = check_text(FN_DAILY, "startDate", "bcbRates.R9", &query.start_date)?;
    if calendar::parse("yyyy-mm-dd", start_date).is_none() {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_DAILY,
            "startDate",
            "bcbRates.R9",
            "startDate must be a real YYYY-MM-DD",
        ));
    }
    let segment = query
        .segment
        .as_deref()
        .map(|s| check_text(FN_DAILY, "segment", "bcbRates.R9", s))
        .transpose()?;
    let modality = query
        .modality
        .as_deref()
        .map(|m| check_text(FN_DAILY, "modality", "bcbRates.R2", m))
        .transpose()?;
    let page = check_page(FN_DAILY, query.page)?;
    let mut filter = format!("InicioPeriodo%20eq%20%27{}%27", literal_of(start_date));
    if let Some(s) = segment {
        let _ = write!(filter, "%20and%20Segmento%20eq%20%27{}%27", literal_of(s));
    }
    if let Some(m) = modality {
        let _ = write!(filter, "%20and%20Modalidade%20eq%20%27{}%27", literal_of(m));
    }
    let skip = (page - 1) * i64::try_from(PAGE_SIZE).unwrap_or(100);
    let path = format!(
        "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo?$filter={filter}&$top={}&$skip={skip}&$format=json",
        PAGE_SIZE + 1
    );
    let body = client.get_body_or_404(&path, None, "bcbRates.R6")?;
    let reply: Reply<RawDailyRow> = client.read(&body)?;
    let mut items = reply
        .value
        .into_iter()
        .map(|row| {
            Ok(DailyRate {
                start_date: row.start_date,
                end_date: row.end_date,
                segment: row.segment,
                modality: row.modality,
                position: text::whole(&client, &row.position)?,
                institution: row.institution,
                cnpj8: row.cnpj8,
                rate_per_month: text::decimal(&client, &row.rate_per_month)?,
                rate_per_year: text::decimal(&client, &row.rate_per_year)?,
            })
        })
        .collect::<Result<Vec<_>, ApiError>>()?;
    let has_more = items.len() > PAGE_SIZE;
    items.truncate(PAGE_SIZE);
    Ok(DailyRatePage { items, has_more })
}

/// Lists available daily periods from `ConsultaDatas` (`tipoModalidade = 'D'`, newest first).
///
/// # Errors
///
/// The kinds of C-ERR-2.
pub fn list_daily_periods() -> Result<Vec<DailyPeriod>, ApiError> {
    list_daily_periods_with(ClientOptions::default())
}

/// [`list_daily_periods`] with options.
///
/// # Errors
///
/// As [`list_daily_periods`], and `InvalidArgument` for a bad option.
pub fn list_daily_periods_with(options: ClientOptions) -> Result<Vec<DailyPeriod>, ApiError> {
    let client = Client::new(FN_PERIODS, BASE_URL, options)?;
    let body = client.get_body_or_404(
        "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json",
        None,
        "bcbRates.R6",
    )?;
    let reply: Reply<RawPeriodRow> = client.read(&body)?;
    Ok(reply
        .value
        .into_iter()
        .map(|row| DailyPeriod {
            start_date: row.start_date,
            end_date: row.end_date,
        })
        .collect())
}

#[cfg(test)]
#[path = "bcb_rates_tests.rs"]
mod tests;
