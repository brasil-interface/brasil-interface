//! Senado Federal Open Data API client (`senado.R1`-`senado.R10`).

use serde_json::Value;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, calendar};

const BASE_URL: &str = "https://legis.senado.leg.br";
const MAX_CODE: i64 = 9_007_199_254_740_991;
const ISO: &str = "yyyy-mm-dd";

/// Public identification details of a senator (`senado.R5`, `senado.R6`, `DEC-512`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Senator {
    /// Senator numeric code as text.
    pub code: String,
    /// Parliamentary display name.
    pub name: String,
    /// Full legal name of the officeholder.
    pub full_name: String,
    /// Gender label as returned by the API.
    pub gender: String,
    /// Party abbreviation, if present.
    pub party: Option<String>,
    /// State abbreviation (UF).
    pub uf: String,
    /// Official photo URL, if present.
    pub photo: Option<String>,
    /// Official Senate profile URL, if present.
    pub page: Option<String>,
    /// Institutional Senate e-mail, if present.
    pub email: Option<String>,
}

/// Identification and basic details of a legislative matter (`senado.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Matter {
    /// Matter numeric code as text.
    pub code: String,
    /// Human-readable identification (e.g. `PL 4507/2023`).
    pub identification: String,
    /// Subtype abbreviation (e.g. `PL`).
    pub subtype: String,
    /// Subtype description (e.g. `Projeto de Lei`).
    pub subtype_description: String,
    /// Matter number, keeping leading zeros.
    pub number: String,
    /// Matter year as text.
    pub year: String,
    /// Whether the matter is currently in progress.
    pub in_progress: bool,
    /// Matter summary text, if present.
    pub summary: Option<String>,
    /// Matter author text, if present.
    pub author: Option<String>,
    /// Presentation ISO date (`YYYY-MM-DD`), if present.
    pub presented_on: Option<String>,
}

fn check_code(function: &'static str, code: i64) -> Result<(), ApiError> {
    if !(1..=MAX_CODE).contains(&code) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "code",
            "senado.R1",
            "code must be an integer from 1 to 2^53 - 1",
        ));
    }
    Ok(())
}

fn as_obj<'a>(
    client: &Client,
    value: &'a Value,
) -> Result<&'a serde_json::Map<String, Value>, ApiError> {
    value
        .as_object()
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "expected a JSON object"))
}

fn req_str(
    client: &Client,
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> Result<String, ApiError> {
    obj.get(key)
        .and_then(Value::as_str)
        .map(str::to_owned)
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing or invalid string field"))
}

fn opt_str(
    client: &Client,
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> Result<Option<String>, ApiError> {
    match obj.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(s)) => Ok(Some(s.clone())),
        Some(_) => Err(client.error(ApiErrorKind::Upstream, "invalid optional string field")),
    }
}

fn opt_date(
    client: &Client,
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> Result<Option<String>, ApiError> {
    match opt_str(client, obj, key)? {
        None => Ok(None),
        Some(s) if calendar::parse(ISO, &s).is_some() => Ok(Some(s)),
        Some(_) => Err(client.error(ApiErrorKind::Upstream, "invalid optional ISO date")),
    }
}

fn senator_of(client: &Client, value: &Value) -> Result<Senator, ApiError> {
    let holder = as_obj(client, value)?;
    let ip_val = holder
        .get("IdentificacaoParlamentar")
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing IdentificacaoParlamentar"))?;
    let ip = as_obj(client, ip_val)?;
    Ok(Senator {
        code: req_str(client, ip, "CodigoParlamentar")?,
        name: req_str(client, ip, "NomeParlamentar")?,
        full_name: req_str(client, ip, "NomeCompletoParlamentar")?,
        gender: req_str(client, ip, "SexoParlamentar")?,
        party: opt_str(client, ip, "SiglaPartidoParlamentar")?,
        uf: req_str(client, ip, "UfParlamentar")?,
        photo: opt_str(client, ip, "UrlFotoParlamentar")?,
        page: opt_str(client, ip, "UrlPaginaParlamentar")?,
        email: opt_str(client, ip, "EmailParlamentar")?,
    })
}

fn matter_of(client: &Client, value: &Value) -> Result<Matter, ApiError> {
    let m = as_obj(client, value)?;
    let im_val = m
        .get("IdentificacaoMateria")
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing IdentificacaoMateria"))?;
    let im = as_obj(client, im_val)?;
    let empty = serde_json::Map::new();
    let db = match m.get("DadosBasicosMateria") {
        None | Some(Value::Null) => &empty,
        Some(v) => as_obj(client, v)?,
    };
    let in_progress = match req_str(client, im, "IndicadorTramitando")?.as_str() {
        "Sim" => true,
        "Não" => false,
        _ => return Err(client.error(ApiErrorKind::Upstream, "invalid IndicadorTramitando")),
    };
    Ok(Matter {
        code: req_str(client, im, "CodigoMateria")?,
        identification: req_str(client, im, "DescricaoIdentificacaoMateria")?,
        subtype: req_str(client, im, "SiglaSubtipoMateria")?,
        subtype_description: req_str(client, im, "DescricaoSubtipoMateria")?,
        number: req_str(client, im, "NumeroMateria")?,
        year: req_str(client, im, "AnoMateria")?,
        in_progress,
        summary: opt_str(client, db, "EmentaMateria")?,
        author: opt_str(client, db, "Autor")?,
        presented_on: opt_date(client, db, "DataApresentacao")?,
    })
}

fn fetch_json(client: &Client, function: &'static str, path: &str) -> Result<Value, ApiError> {
    let reply = client.get(path, None)?;
    if reply.not_found {
        return Err(ApiError::new(
            ApiErrorKind::NotFound,
            function,
            "senado.R8",
            "HTTP 404",
        ));
    }
    serde_json::from_str(&reply.body)
        .map_err(|_| client.error(ApiErrorKind::Upstream, "the reply is not valid JSON"))
}

/// List senators currently in office with default options.
///
/// # Errors
///
/// Returns an [`ApiError`] on network, timeout, rate limit, HTTP 404 or upstream shape errors.
pub fn list_senators() -> Result<Vec<Senator>, ApiError> {
    list_senators_with(ClientOptions::default())
}

/// List senators currently in office (`senado.R2`, `senado.R5`).
///
/// # Errors
///
/// Returns an [`ApiError`] on bad options or network, timeout, rate limit, HTTP 404 or upstream
/// shape errors.
pub fn list_senators_with(options: ClientOptions) -> Result<Vec<Senator>, ApiError> {
    let client = Client::new("senado.listSenators", BASE_URL, options)?;
    let body = fetch_json(
        &client,
        "senado.listSenators",
        "/dadosabertos/senador/lista/atual.json",
    )?;
    let root = as_obj(&client, &body)?
        .get("ListaParlamentarEmExercicio")
        .ok_or_else(|| {
            client.error(
                ApiErrorKind::Upstream,
                "missing ListaParlamentarEmExercicio",
            )
        })?;
    let ps = as_obj(&client, root)?
        .get("Parlamentares")
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing Parlamentares"))?;
    let items = as_obj(&client, ps)?
        .get("Parlamentar")
        .and_then(Value::as_array)
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing Parlamentar array"))?;
    items.iter().map(|item| senator_of(&client, item)).collect()
}

/// Look up a senator by numeric code with default options.
///
/// # Errors
///
/// Returns an [`ApiError`] on invalid code or network, timeout, rate limit, HTTP 404 or upstream
/// shape errors.
pub fn get_senator(code: i64) -> Result<Option<Senator>, ApiError> {
    get_senator_with(code, ClientOptions::default())
}

/// Look up a senator by numeric code (`senado.R1`, `senado.R3`, `senado.R6`, `DEC-511`).
///
/// # Errors
///
/// Returns an [`ApiError`] on bad options, invalid code or network, timeout, rate limit, HTTP 404
/// or upstream shape errors.
pub fn get_senator_with(code: i64, options: ClientOptions) -> Result<Option<Senator>, ApiError> {
    let client = Client::new("senado.getSenator", BASE_URL, options)?;
    check_code("senado.getSenator", code)?;
    let body = fetch_json(
        &client,
        "senado.getSenator",
        &format!("/dadosabertos/senador/{code}.json"),
    )?;
    let det = as_obj(&client, &body)?
        .get("DetalheParlamentar")
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing DetalheParlamentar"))?;
    match as_obj(&client, det)?.get("Parlamentar") {
        None | Some(Value::Null) => Ok(None),
        Some(parl) => senator_of(&client, parl).map(Some),
    }
}

/// Look up a legislative matter by numeric code with default options.
///
/// # Errors
///
/// Returns an [`ApiError`] on invalid code or network, timeout, rate limit, HTTP 404 or upstream
/// shape errors.
pub fn get_matter(code: i64) -> Result<Option<Matter>, ApiError> {
    get_matter_with(code, ClientOptions::default())
}

/// Look up a legislative matter by numeric code (`senado.R1`, `senado.R4`, `senado.R7`, `DEC-511`).
///
/// # Errors
///
/// Returns an [`ApiError`] on bad options, invalid code or network, timeout, rate limit, HTTP 404
/// or upstream shape errors.
pub fn get_matter_with(code: i64, options: ClientOptions) -> Result<Option<Matter>, ApiError> {
    let client = Client::new("senado.getMatter", BASE_URL, options)?;
    check_code("senado.getMatter", code)?;
    let body = fetch_json(
        &client,
        "senado.getMatter",
        &format!("/dadosabertos/materia/{code}.json"),
    )?;
    let det = as_obj(&client, &body)?
        .get("DetalheMateria")
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "missing DetalheMateria"))?;
    match as_obj(&client, det)?.get("Materia") {
        None | Some(Value::Null) => Ok(None),
        Some(mat) => matter_of(&client, mat).map(Some),
    }
}

#[cfg(test)]
#[path = "senado_tests.rs"]
mod tests;
