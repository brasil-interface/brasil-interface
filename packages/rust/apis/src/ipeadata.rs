//! IPEADATA `OData` v4 client: series metadata and observations (`ipeadata.R1`-`ipeadata.R8`).

use std::fmt::Write as _;

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, calendar, text};

const BASE_URL: &str = "https://www.ipeadata.gov.br";
const API_PREFIX: &str = "/api/odata4";
const ISO: &str = "yyyy-mm-dd";
const MAX_EXP: u16 = 324;

/// Metadata record of one IPEADATA series (`ipeadata.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SeriesMetadata {
    /// Series code (`SERCODIGO`).
    pub code: String,
    /// Series name (`SERNOME`).
    pub name: Option<String>,
    /// Methodology comment (`SERCOMENTARIO`).
    pub comment: Option<String>,
    /// Last update ISO timestamp (`SERATUALIZACAO`).
    pub updated_at: Option<String>,
    /// Database name (`BASNOME`).
    pub base: Option<String>,
    /// Source acronym (`FNTSIGLA`).
    pub source_acronym: Option<String>,
    /// Full source name (`FNTNOME`).
    pub source_name: Option<String>,
    /// Source URL (`FNTURL`).
    pub source_url: Option<String>,
    /// Periodicity (`PERNOME`).
    pub frequency: Option<String>,
    /// Measurement unit (`UNINOME`).
    pub unit: Option<String>,
    /// Multiplier (`MULNOME`).
    pub multiplier: Option<String>,
    /// Series status (`SERSTATUS`).
    pub status: Option<String>,
    /// Theme code (`TEMCODIGO`).
    pub theme_code: i64,
    /// Country code (`PAICODIGO`).
    pub country_code: Option<String>,
    /// Whether observations are numeric (`SERNUMERICA`).
    pub numeric: Option<bool>,
}

/// One observation of an IPEADATA time series (`ipeadata.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SeriesValue {
    /// Series code (`SERCODIGO`).
    pub code: String,
    /// ISO date `YYYY-MM-DD` from `VALDATA`.
    pub date: String,
    /// Plain decimal value from `VALVALOR`, or `None` when null (`DEC-530`).
    pub value: Option<String>,
    /// Geographic level (`NIVNOME`).
    pub territory_level: String,
    /// Geographic code (`TERCODIGO`).
    pub territory_code: String,
}

#[derive(Deserialize)]
struct Envelope<T> {
    value: Vec<T>,
}

#[derive(Deserialize)]
struct RawMeta {
    #[serde(rename = "SERCODIGO")]
    code: String,
    #[serde(rename = "SERNOME")]
    name: Box<RawValue>,
    #[serde(rename = "SERCOMENTARIO")]
    comment: Box<RawValue>,
    #[serde(rename = "SERATUALIZACAO")]
    updated_at: Box<RawValue>,
    #[serde(rename = "BASNOME")]
    base: Box<RawValue>,
    #[serde(rename = "FNTSIGLA")]
    source_acronym: Box<RawValue>,
    #[serde(rename = "FNTNOME")]
    source_name: Box<RawValue>,
    #[serde(rename = "FNTURL")]
    source_url: Box<RawValue>,
    #[serde(rename = "PERNOME")]
    frequency: Box<RawValue>,
    #[serde(rename = "UNINOME")]
    unit: Box<RawValue>,
    #[serde(rename = "MULNOME")]
    multiplier: Box<RawValue>,
    #[serde(rename = "SERSTATUS")]
    status: Box<RawValue>,
    #[serde(rename = "TEMCODIGO")]
    theme_code: Box<RawValue>,
    #[serde(rename = "PAICODIGO")]
    country_code: Box<RawValue>,
    #[serde(rename = "SERNUMERICA")]
    numeric: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawValueRow {
    #[serde(rename = "SERCODIGO")]
    code: String,
    #[serde(rename = "VALDATA")]
    date: String,
    #[serde(rename = "VALVALOR")]
    value: Box<RawValue>,
    #[serde(rename = "NIVNOME")]
    territory_level: String,
    #[serde(rename = "TERCODIGO")]
    territory_code: String,
}

fn series_code_of<'a>(function: &'static str, value: &'a str) -> Result<&'a str, ApiError> {
    let refused = |message| {
        ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "seriesCode",
            "ipeadata.R1",
            message,
        )
    };
    if !text::within_cap(value) {
        return Err(refused("seriesCode has more than 256 code points"));
    }
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(refused("seriesCode is empty"));
    }
    Ok(trimmed)
}

fn encode_literal(value: &str) -> String {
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

fn opt_bool(client: &Client, raw: &RawValue) -> Result<Option<bool>, ApiError> {
    match raw.get() {
        "null" => Ok(None),
        "true" => Ok(Some(true)),
        "false" => Ok(Some(false)),
        _ => Err(client.error(ApiErrorKind::Upstream, "expected boolean or null")),
    }
}

fn req_int32(client: &Client, raw: &RawValue) -> Result<i64, ApiError> {
    let short = text::decimal(client, raw)?;
    let Ok(n) = short.parse::<i64>() else {
        return Err(client.error(ApiErrorKind::Upstream, "expected int32"));
    };
    if short == "-0" || !(-2_147_483_648..=2_147_483_647).contains(&n) {
        return Err(client.error(ApiErrorKind::Upstream, "expected int32"));
    }
    Ok(n)
}

fn iso_date_prefix(client: &Client, raw: &str) -> Result<String, ApiError> {
    let Some(day) = raw.get(..10) else {
        return Err(client.error(ApiErrorKind::Upstream, "invalid VALDATA"));
    };
    if matches!(raw.as_bytes().get(10), Some(b) if *b != b'T') {
        return Err(client.error(ApiErrorKind::Upstream, "invalid VALDATA"));
    }
    if calendar::parse(ISO, day).is_none() {
        return Err(client.error(ApiErrorKind::Upstream, "invalid VALDATA"));
    }
    Ok(day.to_owned())
}

fn plain_decimal(client: &Client, raw: &RawValue) -> Result<Option<String>, ApiError> {
    let token = raw.get();
    if token == "null" {
        return Ok(None);
    }
    let bad = || client.error(ApiErrorKind::Upstream, "invalid VALVALOR");
    if !matches!(token.as_bytes().first(), Some(b'-' | b'0'..=b'9')) {
        return Err(bad());
    }
    let (sign, rest) = token.strip_prefix('-').map_or(("", token), |r| ("-", r));
    let (mantissa, exp_str) = rest.find(['e', 'E']).map_or((rest, None), |pos| {
        let (m, e) = rest.split_at(pos);
        (m, e.get(1..))
    });
    let (int_part, frac_part) = mantissa.split_once('.').unwrap_or((mantissa, ""));
    let (neg_exp, shift) = match exp_str {
        None => (false, 0usize),
        Some(e) => {
            let (neg, digits) = e.strip_prefix('-').map_or_else(
                || (false, e.strip_prefix('+').unwrap_or(e)),
                |rest| (true, rest),
            );
            let Some(mag) = digits.parse::<u16>().ok().filter(|&m| m <= MAX_EXP) else {
                return Err(bad());
            };
            (neg, usize::from(mag))
        }
    };
    let digits = format!("{int_part}{frac_part}");
    let mut out = if neg_exp {
        if shift >= int_part.len() {
            format!("0.{}{digits}", "0".repeat(shift - int_part.len()))
        } else {
            let (left, right) = digits.split_at(int_part.len() - shift);
            format!("{left}.{right}")
        }
    } else if shift >= frac_part.len() {
        format!("{digits}{}", "0".repeat(shift - frac_part.len()))
    } else {
        let (left, right) = digits.split_at(int_part.len() + shift);
        format!("{left}.{right}")
    };
    if let Some((head_raw, tail_raw)) = out.split_once('.') {
        let head = head_raw.trim_start_matches('0');
        let head = if head.is_empty() { "0" } else { head };
        let tail = tail_raw.trim_end_matches('0');
        out = if tail.is_empty() {
            head.to_owned()
        } else {
            format!("{head}.{tail}")
        };
    } else {
        let head = out.trim_start_matches('0');
        out = if head.is_empty() {
            "0".to_owned()
        } else {
            head.to_owned()
        };
    }
    Ok(Some(if out == "0" {
        out
    } else {
        format!("{sign}{out}")
    }))
}

fn convert_meta(client: &Client, row: RawMeta) -> Result<SeriesMetadata, ApiError> {
    Ok(SeriesMetadata {
        code: row.code,
        name: text::optional_text(client, &row.name)?,
        comment: text::optional_text(client, &row.comment)?,
        updated_at: text::optional_text(client, &row.updated_at)?,
        base: text::optional_text(client, &row.base)?,
        source_acronym: text::optional_text(client, &row.source_acronym)?,
        source_name: text::optional_text(client, &row.source_name)?,
        source_url: text::optional_text(client, &row.source_url)?,
        frequency: text::optional_text(client, &row.frequency)?,
        unit: text::optional_text(client, &row.unit)?,
        multiplier: text::optional_text(client, &row.multiplier)?,
        status: text::optional_text(client, &row.status)?,
        theme_code: req_int32(client, &row.theme_code)?,
        country_code: text::optional_text(client, &row.country_code)?,
        numeric: opt_bool(client, &row.numeric)?,
    })
}

fn convert_value(client: &Client, row: RawValueRow) -> Result<SeriesValue, ApiError> {
    Ok(SeriesValue {
        code: row.code,
        date: iso_date_prefix(client, &row.date)?,
        value: plain_decimal(client, &row.value)?,
        territory_level: row.territory_level,
        territory_code: row.territory_code,
    })
}

/// Metadata of one IPEADATA series (`SERCODIGO`), or `None` when not found (`ipeadata.R3`, `R5`).
///
/// # Errors
///
/// `InvalidArgument` for an empty code or one over 256 code points. Else the kinds of C-ERR-2.
pub fn get_metadata(series_code: &str) -> Result<Option<SeriesMetadata>, ApiError> {
    get_metadata_with(series_code, ClientOptions::default())
}

/// [`get_metadata`] with options.
///
/// # Errors
///
/// As [`get_metadata`], plus `InvalidArgument` for bad options.
pub fn get_metadata_with(
    series_code: &str,
    options: ClientOptions,
) -> Result<Option<SeriesMetadata>, ApiError> {
    const FN: &str = "ipeadata.getMetadata";
    let client = Client::new(FN, BASE_URL, options)?;
    let code = encode_literal(series_code_of(FN, series_code)?);
    let path = format!("{API_PREFIX}/Metadados('{code}')");
    let body = client.get_body_or_404(&path, None, "ipeadata.R6")?;
    let mut envelope: Envelope<RawMeta> = client.read(&body)?;
    match (envelope.value.len(), envelope.value.pop()) {
        (0, _) => Ok(None),
        (1, Some(row)) => convert_meta(&client, row).map(Some),
        _ => Err(client.error(ApiErrorKind::Upstream, "expected at most one metadata row")),
    }
}

/// Every observation of one IPEADATA series (`SERCODIGO`), in service order (`ipeadata.R4`, `R5`).
///
/// # Errors
///
/// `InvalidArgument` for an empty code or one over 256 code points. Else the kinds of C-ERR-2.
pub fn get_values(series_code: &str) -> Result<Vec<SeriesValue>, ApiError> {
    get_values_with(series_code, ClientOptions::default())
}

/// [`get_values`] with options.
///
/// # Errors
///
/// As [`get_values`], plus `InvalidArgument` for bad options.
pub fn get_values_with(
    series_code: &str,
    options: ClientOptions,
) -> Result<Vec<SeriesValue>, ApiError> {
    const FN: &str = "ipeadata.getValues";
    let client = Client::new(FN, BASE_URL, options)?;
    let code = encode_literal(series_code_of(FN, series_code)?);
    let path = format!("{API_PREFIX}/ValoresSerie(SERCODIGO='{code}')");
    let body = client.get_body_or_404(&path, None, "ipeadata.R6")?;
    let envelope: Envelope<RawValueRow> = client.read(&body)?;
    envelope
        .value
        .into_iter()
        .map(|row| convert_value(&client, row))
        .collect()
}

#[cfg(test)]
mod tests {
    use serde_json::from_str;

    use super::*;

    const FULL_META: &str = r#"{"SERCODIGO":"S","SERNOME":"Name","SERCOMENTARIO":null,"SERATUALIZACAO":"2026-01-01T00:00:00Z","BASNOME":"Macro","FNTSIGLA":"IBGE","FNTNOME":"IBGE","FNTURL":"www.ibge.gov.br","PERNOME":"Mensal","UNINOME":"-","MULNOME":null,"SERSTATUS":"A","TEMCODIGO":9,"PAICODIGO":"BRA","SERNUMERICA":false}"#;

    #[test]
    fn encodes_quotes_and_expands_decimals() {
        assert_eq!(encode_literal("A'B*C"), "A%27%27B%2AC");
        let client = Client::new("ipeadata.getValues", BASE_URL, ClientOptions::default()).unwrap();
        let cases = [
            ("7.6183E-09", Some("0.0000000076183")),
            ("12.3e-1", Some("1.23")),
            ("1.23e+1", Some("12.3")),
            ("1.23e4", Some("12300")),
            ("-0.0", Some("0")),
            ("0", Some("0")),
            ("12.50", Some("12.5")),
            ("64360.0", Some("64360")),
            ("null", None),
        ];
        for (raw, want) in cases {
            let rv: Box<RawValue> = from_str(raw).unwrap();
            assert_eq!(plain_decimal(&client, &rv).unwrap().as_deref(), want);
        }
        for raw in ["1e325", "1e-325", "1e-2147483648", r#""1""#] {
            let bad: Box<RawValue> = from_str(raw).unwrap();
            assert_eq!(
                plain_decimal(&client, &bad).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
    }

    #[test]
    fn checks_metadata_dates_ints_bools_and_wrappers() {
        let client =
            Client::new("ipeadata.getMetadata", BASE_URL, ClientOptions::default()).unwrap();
        let bool_cases = [
            ("null", Ok(None)),
            ("true", Ok(Some(true))),
            ("false", Ok(Some(false))),
            (r#""yes""#, Err(ApiErrorKind::Upstream)),
        ];
        for (raw, want) in bool_cases {
            let rv: Box<RawValue> = from_str(raw).unwrap();
            assert_eq!(opt_bool(&client, &rv).map_err(|e| e.kind), want);
        }
        for raw in [
            r#""abc""#,
            "1.5",
            "99999999999999999999",
            "2147483648",
            "-2147483649",
        ] {
            let rv: Box<RawValue> = from_str(raw).unwrap();
            assert_eq!(
                req_int32(&client, &rv).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
        for bad in ["bad", "2024-01-01\n", "2024-02-30T00:00:00Z"] {
            assert_eq!(
                iso_date_prefix(&client, bad).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
        let ok_meta: RawMeta = from_str(FULL_META).unwrap();
        assert_eq!(convert_meta(&client, ok_meta).unwrap().numeric, Some(false));
        let bad_fields = [
            (r#""SERNOME":"Name""#, r#""SERNOME":1"#),
            (r#""SERCOMENTARIO":null"#, r#""SERCOMENTARIO":1"#),
            (
                r#""SERATUALIZACAO":"2026-01-01T00:00:00Z""#,
                r#""SERATUALIZACAO":1"#,
            ),
            (r#""BASNOME":"Macro""#, r#""BASNOME":1"#),
            (r#""FNTSIGLA":"IBGE""#, r#""FNTSIGLA":1"#),
            (r#""FNTNOME":"IBGE""#, r#""FNTNOME":1"#),
            (r#""FNTURL":"www.ibge.gov.br""#, r#""FNTURL":1"#),
            (r#""PERNOME":"Mensal""#, r#""PERNOME":1"#),
            (r#""UNINOME":"-""#, r#""UNINOME":1"#),
            (r#""MULNOME":null"#, r#""MULNOME":1"#),
            (r#""SERSTATUS":"A""#, r#""SERSTATUS":1"#),
            (r#""TEMCODIGO":9"#, r#""TEMCODIGO":1.5"#),
            (r#""PAICODIGO":"BRA""#, r#""PAICODIGO":1"#),
            (r#""SERNUMERICA":false"#, r#""SERNUMERICA":"yes""#),
        ];
        for (from, to) in bad_fields {
            let broken: RawMeta = from_str(&FULL_META.replace(from, to)).unwrap();
            assert_eq!(
                convert_meta(&client, broken).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
        assert_eq!(
            series_code_of("ipeadata.getValues", "").unwrap_err().kind,
            ApiErrorKind::InvalidArgument
        );
        assert_eq!(
            series_code_of("ipeadata.getValues", &"x".repeat(257))
                .unwrap_err()
                .kind,
            ApiErrorKind::InvalidArgument
        );
        for row_json in [
            r#"{"SERCODIGO":"S","VALDATA":"bad","VALVALOR":1,"NIVNOME":"","TERCODIGO":""}"#,
            r#"{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":"1","NIVNOME":"","TERCODIGO":""}"#,
        ] {
            let row: RawValueRow = from_str(row_json).unwrap();
            assert_eq!(
                convert_value(&client, row).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
        let ok_row: RawValueRow = from_str(
            r#"{"SERCODIGO":"S","VALDATA":"2024-01-01","VALVALOR":1,"NIVNOME":"","TERCODIGO":""}"#,
        )
        .unwrap();
        assert_eq!(convert_value(&client, ok_row).unwrap().date, "2024-01-01");
    }
}
