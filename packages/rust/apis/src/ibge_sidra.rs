//! IBGE SIDRA aggregate tables client (`ibgeSidra.R1` to `R8`).
//!
//! No API key. Exact decimal text is preserved; IBGE's four official non-numeric
//! conventional symbols (`-`, `..`, `...`, `X`) map to `value: None` plus `status`.

use crate::http::{Client, Refusal};
use crate::{ApiError, ApiErrorKind, ClientOptions, text};
use serde_json::{Map, Value};

const FUNCTION: &str = "ibgeSidra.query";
const BASE_URL: &str = "https://apisidra.ibge.gov.br";
const MAX_CLASSIFICATIONS: usize = 10;
const HEADER_NC: &str = "Nível Territorial (Código)";
const HEADER_V: &str = "Valor";

/// One classification filter passed in [`SidraQuery::classifications`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidraClassificationFilter {
    /// Numeric SIDRA classification id (for example `"81"`).
    pub id: String,
    /// Categories expression (for example `"all"` or `"4,5"`).
    pub categories: String,
}

/// Query parameters for an IBGE SIDRA aggregate table (`ibgeSidra.R1`, `R2`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidraQuery {
    /// Numeric SIDRA table id (for example `"1612"`).
    pub table: String,
    /// Territorial level code (for example `"1"` for Brasil).
    pub territory_level: String,
    /// Territorial unit filter (`"all"`, code, comma list or hyphen range).
    pub territory: String,
    /// Variable filter (`"all"`, `"allxp"`, code or comma list).
    pub variable: String,
    /// Period filter (`"all"`, `"last"`, `"first"`, `"last N"`, `"first N"`, code, list or range).
    pub period: String,
    /// Optional list of classification filters (at most 10 entries).
    pub classifications: Option<Vec<SidraClassificationFilter>>,
}

/// One classification dimension returned on a SIDRA data row (`ibgeSidra.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidraCategory {
    /// Classification label from the header row (`D{k}N`).
    pub classification: String,
    /// Category code from the data row (`D{k}C`).
    pub code: String,
    /// Category name from the data row (`D{k}N`).
    pub name: String,
}

/// One data row returned by IBGE SIDRA (`ibgeSidra.R4`, `R5`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidraValue {
    /// Territorial level code (`NC`).
    pub level_code: String,
    /// Territorial level name (`NN`).
    pub level_name: String,
    /// Territorial unit code (`D1C`).
    pub territory_code: String,
    /// Territorial unit name (`D1N`).
    pub territory_name: String,
    /// Variable code (`D2C`).
    pub variable_code: String,
    /// Variable name (`D2N`).
    pub variable_name: String,
    /// Period code (`D3C`).
    pub period_code: String,
    /// Period name (`D3N`).
    pub period_name: String,
    /// Unit code (`MC`), when present and non-empty.
    pub unit_code: Option<String>,
    /// Unit name (`MN`), when present and non-empty.
    pub unit_name: Option<String>,
    /// Every `D4+` classification present in the header/data rows in ascending index order.
    pub classifications: Vec<SidraCategory>,
    /// Exact decimal text from `V`, or `None` for IBGE conventional symbols.
    pub value: Option<String>,
    /// Symbol meaning (`zero`, `not_applicable`, `not_available`, `suppressed`, `range`), or `None`.
    pub status: Option<String>,
    /// Range letter (`A`-`Z`, except `X`) when `status` is `"range"`, or `None`.
    pub range_code: Option<String>,
}

fn is_digits(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

fn is_code_list(s: &str, allow_hyphen: bool) -> bool {
    if s.is_empty() {
        return false;
    }
    let mut need_digit = true;
    for b in s.bytes() {
        if b.is_ascii_digit() {
            need_digit = false;
        } else if (b == b',' || (allow_hyphen && b == b'-')) && !need_digit {
            need_digit = true;
        } else {
            return false;
        }
    }
    !need_digit
}

fn is_territory(s: &str) -> bool {
    s == "all" || is_code_list(s, true)
}

fn is_variable(s: &str) -> bool {
    s == "all" || s == "allxp" || is_code_list(s, false)
}

fn is_period(s: &str) -> bool {
    if matches!(s, "all" | "last" | "first") || is_code_list(s, true) {
        return true;
    }
    let rest = s.strip_prefix("last ").or_else(|| s.strip_prefix("first "));
    rest.is_some_and(|n| is_digits(n) && !n.starts_with('0'))
}

fn is_decimal(s: &str) -> bool {
    let body = s.strip_prefix('-').unwrap_or(s);
    match body.split_once('.') {
        Some((int, frac)) => is_digits(int) && is_digits(frac),
        None => is_digits(body),
    }
}

fn check_text<'a>(
    field: &'static str,
    value: &'a str,
    ok: fn(&str) -> bool,
) -> Result<&'a str, ApiError> {
    if !text::within_cap(value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FUNCTION,
            field,
            "ibgeSidra.R1",
            "value has more than 256 code points",
        ));
    }
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FUNCTION,
            field,
            "ibgeSidra.R1",
            "value is empty",
        ));
    }
    if !ok(trimmed) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FUNCTION,
            field,
            "ibgeSidra.R2",
            "value does not match SIDRA grammar",
        ));
    }
    Ok(trimmed)
}

fn req_str(client: &Client, row: &Map<String, Value>, key: &str) -> Result<String, ApiError> {
    row.get(key)
        .and_then(Value::as_str)
        .map(str::to_owned)
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing or invalid SIDRA field"))
}

fn opt_str(
    client: &Client,
    row: &Map<String, Value>,
    key: &str,
) -> Result<Option<String>, ApiError> {
    match row.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(s)) if s.is_empty() => Ok(None),
        Some(Value::String(s)) => Ok(Some(s.clone())),
        Some(_) => Err(client.error(ApiErrorKind::Upstream, "invalid optional SIDRA field")),
    }
}

fn dim_index(key: &str) -> Option<usize> {
    let digits = key.strip_prefix('D')?.strip_suffix('N')?;
    if !is_digits(digits) {
        return None;
    }
    // An index over the range is the largest one, which no row has.
    Some(digits.parse().unwrap_or(usize::MAX)).filter(|&n| n >= 4)
}

fn classification_slots(
    client: &Client,
    header: &Map<String, Value>,
) -> Result<Vec<(usize, String)>, ApiError> {
    let mut slots = Vec::new();
    for (key, value) in header {
        if let Some(index) = dim_index(key) {
            let label = value.as_str().ok_or_else(|| {
                client.error(ApiErrorKind::Upstream, "invalid classification header")
            })?;
            slots.push((index, label.to_owned()));
        }
    }
    slots.sort_by_key(|(index, _)| *index);
    Ok(slots)
}

const fn is_range_code(s: &str) -> bool {
    matches!(s.as_bytes(), [b @ b'A'..=b'Z'] if *b != b'X')
}

struct ParsedValue {
    value: Option<String>,
    status: Option<String>,
    range_code: Option<String>,
}

fn parse_value(client: &Client, row: &Map<String, Value>) -> Result<ParsedValue, ApiError> {
    let raw = req_str(client, row, "V")?;
    let status = match raw.as_str() {
        "-" => Some("zero"),
        ".." => Some("not_applicable"),
        "..." => Some("not_available"),
        "X" => Some("suppressed"),
        _ => None,
    };
    if let Some(mark) = status {
        return Ok(ParsedValue {
            value: None,
            status: Some(mark.to_owned()),
            range_code: None,
        });
    }
    if is_range_code(&raw) {
        return Ok(ParsedValue {
            value: None,
            status: Some("range".to_owned()),
            range_code: Some(raw),
        });
    }
    if is_decimal(&raw) {
        return Ok(ParsedValue {
            value: Some(raw),
            status: None,
            range_code: None,
        });
    }
    Err(client.error(ApiErrorKind::Upstream, "invalid SIDRA value"))
}

fn parse_row(
    client: &Client,
    item: &Value,
    slots: &[(usize, String)],
) -> Result<SidraValue, ApiError> {
    let row = item
        .as_object()
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "SIDRA row is not an object"))?;
    let pv = parse_value(client, row)?;
    let mut classifications = Vec::with_capacity(slots.len());
    for (idx, label) in slots {
        classifications.push(SidraCategory {
            classification: label.clone(),
            code: req_str(client, row, &format!("D{idx}C"))?,
            name: req_str(client, row, &format!("D{idx}N"))?,
        });
    }
    Ok(SidraValue {
        level_code: req_str(client, row, "NC")?,
        level_name: req_str(client, row, "NN")?,
        territory_code: req_str(client, row, "D1C")?,
        territory_name: req_str(client, row, "D1N")?,
        variable_code: req_str(client, row, "D2C")?,
        variable_name: req_str(client, row, "D2N")?,
        period_code: req_str(client, row, "D3C")?,
        period_name: req_str(client, row, "D3N")?,
        unit_code: opt_str(client, row, "MC")?,
        unit_name: opt_str(client, row, "MN")?,
        classifications,
        value: pv.value,
        status: pv.status,
        range_code: pv.range_code,
    })
}

fn parse_body(client: &Client, body: &str) -> Result<Vec<SidraValue>, ApiError> {
    let json: Value = serde_json::from_str(body)
        .map_err(|_| client.error(ApiErrorKind::Upstream, "reply is not JSON"))?;
    let rows = json
        .as_array()
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "reply is not an array"))?;
    let Some((header_val, data_rows)) = rows.split_first() else {
        return Err(client.error(ApiErrorKind::Upstream, "missing SIDRA header row"));
    };
    let header = header_val
        .as_object()
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing SIDRA header row"))?;
    if header.get("NC").and_then(Value::as_str) != Some(HEADER_NC)
        || header.get("V").and_then(Value::as_str) != Some(HEADER_V)
    {
        return Err(client.error(ApiErrorKind::Upstream, "invalid SIDRA header row"));
    }
    let slots = classification_slots(client, header)?;
    data_rows
        .iter()
        .map(|r| parse_row(client, r, &slots))
        .collect()
}

/// Queries an IBGE SIDRA aggregate table with default options.
///
/// # Errors
///
/// Returns [`ApiError`] for invalid parameters (`invalid_argument`), HTTP 400 (`invalid_input`),
/// HTTP 404 (`not_found`), rate limits (`rate_limited`), network/timeout failures, or invalid bodies.
pub fn query(q: &SidraQuery) -> Result<Vec<SidraValue>, ApiError> {
    query_with(q, ClientOptions::default())
}

/// Queries an IBGE SIDRA aggregate table with custom [`ClientOptions`].
///
/// Live API enforces a limit of 100,000 values per request and returns HTTP 400 (`invalid_input`).
///
/// # Errors
///
/// Returns [`ApiError`] for bad options or query fields, HTTP errors, network/timeout failures,
/// or responses outside the SIDRA JSON shape.
pub fn query_with(q: &SidraQuery, options: ClientOptions) -> Result<Vec<SidraValue>, ApiError> {
    let client = Client::new(FUNCTION, BASE_URL, options)?;
    let table = check_text("table", &q.table, is_digits)?;
    let level = check_text("territoryLevel", &q.territory_level, is_digits)?;
    let territory = check_text("territory", &q.territory, is_territory)?;
    let variable = check_text("variable", &q.variable, is_variable)?;
    let period = check_text("period", &q.period, is_period)?;
    let filters = q.classifications.as_deref().unwrap_or(&[]);
    if filters.len() > MAX_CLASSIFICATIONS {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FUNCTION,
            "classifications",
            "ibgeSidra.R2",
            "classifications accepts at most 10 entries",
        ));
    }
    let encoded_period = period.replace(' ', "%20");
    let mut path =
        format!("/values/t/{table}/n{level}/{territory}/v/{variable}/p/{encoded_period}");
    for filter in filters {
        let cid = check_text("id", &filter.id, is_digits)?;
        let cats = check_text("categories", &filter.categories, is_territory)?;
        path = format!("{path}/c{cid}/{cats}");
    }
    let refusal = Refusal {
        field: "query",
        rule: "ibgeSidra.R6",
    };
    let body = client.get_body_or_404(&path, Some(refusal), "ibgeSidra.R6")?;
    parse_body(&client, &body)
}

#[cfg(test)]
mod tests;
