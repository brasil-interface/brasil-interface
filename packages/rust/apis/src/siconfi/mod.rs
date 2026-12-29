//! Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (`siconfi.R1`-`siconfi.R10`).

mod types;

pub use types::{
    DcaEntry, GetDcaOptions, GetRgfOptions, GetRreoOptions, Periodicity, RgfEntry, RreoEntry,
    SiconfiEntity, StatementType,
};

use std::fmt::Write as _;

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, text};

const BASE_URL: &str = "https://apidatalake.tesouro.gov.br";
const PREFIX: &str = "/ords/siconfi/tt";
const MAX_PAGES: usize = 20;
const YEAR_MIN: i64 = 1;
const YEAR_MAX: i64 = 9999;
const ENTITY_MIN: i64 = 1;
const ENTITY_MAX: i64 = 9_999_999;
const RREO_MAX: i64 = 6;
const RGF_Q_MAX: i64 = 3;
const RGF_S_MAX: i64 = 2;

const FN_ENTITIES: &str = "siconfi.listEntities";
const FN_RREO: &str = "siconfi.getRreo";
const FN_RGF: &str = "siconfi.getRgf";
const FN_DCA: &str = "siconfi.getDca";

#[derive(Deserialize)]
struct Page {
    items: Vec<Box<RawValue>>,
    #[serde(rename = "hasMore")]
    has_more: bool,
}

#[derive(Deserialize)]
struct RawEntity {
    cod_ibge: Box<RawValue>,
    ente: String,
    capital: String,
    regiao: String,
    uf: Box<RawValue>,
    esfera: String,
    exercicio: Box<RawValue>,
    populacao: Box<RawValue>,
    cnpj: String,
}

#[derive(Deserialize)]
struct RawRreo {
    exercicio: Box<RawValue>,
    demonstrativo: String,
    periodo: Box<RawValue>,
    periodicidade: String,
    instituicao: String,
    cod_ibge: Box<RawValue>,
    uf: String,
    populacao: Box<RawValue>,
    anexo: String,
    esfera: String,
    rotulo: String,
    coluna: String,
    cod_conta: String,
    conta: String,
    valor: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawRgf {
    exercicio: Box<RawValue>,
    periodo: Box<RawValue>,
    periodicidade: String,
    instituicao: String,
    cod_ibge: Box<RawValue>,
    uf: String,
    co_poder: String,
    populacao: Box<RawValue>,
    anexo: String,
    esfera: String,
    rotulo: String,
    coluna: String,
    cod_conta: String,
    conta: String,
    valor: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawDca {
    exercicio: Box<RawValue>,
    instituicao: String,
    cod_ibge: Box<RawValue>,
    uf: String,
    anexo: String,
    rotulo: String,
    coluna: String,
    cod_conta: String,
    conta: String,
    valor: Box<RawValue>,
    populacao: Box<RawValue>,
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

fn whole_arg(
    function: &'static str,
    field: &'static str,
    rule: &'static str,
    value: i64,
    lo: i64,
    hi: i64,
) -> Result<i64, ApiError> {
    if (lo..=hi).contains(&value) {
        return Ok(value);
    }
    Err(ApiError::refused(
        ApiErrorKind::InvalidArgument,
        function,
        field,
        rule,
        &format!("{field} must be between {lo} and {hi}"),
    ))
}

fn annex_opt(function: &'static str, value: Option<String>) -> Result<Option<String>, ApiError> {
    let Some(raw) = value else {
        return Ok(None);
    };
    if !text::within_cap(&raw) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "annex",
            "siconfi.R7",
            "annex is over 256 code points",
        ));
    }
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "annex",
            "siconfi.R7",
            "annex is empty",
        ));
    }
    Ok(Some(trimmed.to_owned()))
}

fn power_arg(value: &str) -> Result<&'static str, ApiError> {
    let refused = || {
        ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_RGF,
            "power",
            "siconfi.R5",
            "power must be E, L, J, M or D",
        )
    };
    if !text::within_cap(value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_RGF,
            "power",
            "siconfi.R5",
            "power is over 256 code points",
        ));
    }
    match value.trim().to_ascii_uppercase().as_str() {
        "E" => Ok("E"),
        "L" => Ok("L"),
        "J" => Ok("J"),
        "M" => Ok("M"),
        "D" => Ok("D"),
        _ => Err(refused()),
    }
}

fn fetch_all(
    client: &Client,
    fn_name: &'static str,
    path: &str,
) -> Result<Vec<Box<RawValue>>, ApiError> {
    let mut out = Vec::new();
    let mut offset = 0usize;
    let sep = if path.contains('?') { '&' } else { '?' };
    for _ in 0..MAX_PAGES {
        let page_path = if offset == 0 {
            path.to_owned()
        } else {
            format!("{path}{sep}offset={offset}")
        };
        let body = client.get_body_or_404(&page_path, None, "siconfi.R9")?;
        let page: Page = serde_json::from_str(&body).map_err(|_| {
            ApiError::new(
                ApiErrorKind::Upstream,
                fn_name,
                "siconfi.R2",
                "reply missing items or hasMore",
            )
        })?;
        if page.has_more && page.items.is_empty() {
            return Err(ApiError::new(
                ApiErrorKind::Upstream,
                fn_name,
                "siconfi.R2",
                "empty page with hasMore=true",
            ));
        }
        let added = page.items.len();
        out.extend(page.items);
        if !page.has_more {
            return Ok(out);
        }
        offset += added;
    }
    Err(ApiError::new(
        ApiErrorKind::Upstream,
        fn_name,
        "siconfi.R2",
        "too many pages",
    ))
}

fn capital_of(raw: &str) -> Result<bool, ApiError> {
    match raw.trim() {
        "1" => Ok(true),
        "0" => Ok(false),
        _ => Err(ApiError::new(
            ApiErrorKind::Upstream,
            FN_ENTITIES,
            "siconfi.R3",
            "invalid capital flag",
        )),
    }
}

/// Lists all federative entities registered in SICONFI (`/entes`).
///
/// # Errors
///
/// Returns network, timeout, rate-limit, not-found, or upstream errors.
pub fn list_entities() -> Result<Vec<SiconfiEntity>, ApiError> {
    list_entities_with(ClientOptions::default())
}

/// [`list_entities`] with client options.
///
/// # Errors
///
/// Same as [`list_entities`], plus `InvalidArgument` for invalid options.
pub fn list_entities_with(options: ClientOptions) -> Result<Vec<SiconfiEntity>, ApiError> {
    let client = Client::new(FN_ENTITIES, BASE_URL, options)?;
    let rows = fetch_all(&client, FN_ENTITIES, &format!("{PREFIX}/entes"))?;
    rows.into_iter()
        .map(|raw| {
            let r: RawEntity = client.read(raw.get())?;
            Ok(SiconfiEntity {
                ibge_code: text::whole(&client, &r.cod_ibge)?,
                name: r.ente,
                is_capital: capital_of(&r.capital)?,
                region: r.regiao,
                uf: text::optional_text(&client, &r.uf)?,
                sphere: r.esfera,
                year: text::whole(&client, &r.exercicio)?,
                population: text::whole(&client, &r.populacao)?,
                cnpj: r.cnpj,
            })
        })
        .collect()
}

/// Queries rows from the Summary Budget Execution Report (`/rreo`).
///
/// # Errors
///
/// Returns `InvalidArgument` for out-of-range arguments, or network/upstream errors.
pub fn get_rreo(year: i64, period: i64, entity_code: i64) -> Result<Vec<RreoEntry>, ApiError> {
    get_rreo_with(year, period, entity_code, GetRreoOptions::default())
}

/// [`get_rreo`] with options.
///
/// # Errors
///
/// Same as [`get_rreo`], plus `InvalidArgument` for invalid options.
pub fn get_rreo_with(
    year: i64,
    period: i64,
    entity_code: i64,
    options: GetRreoOptions,
) -> Result<Vec<RreoEntry>, ApiError> {
    let client = Client::new(
        FN_RREO,
        BASE_URL,
        ClientOptions {
            base_url: options.base_url,
            timeout: options.timeout,
            user_agent: options.user_agent,
        },
    )?;
    let annex = annex_opt(FN_RREO, options.annex)?;
    let y = whole_arg(FN_RREO, "year", "siconfi.R4", year, YEAR_MIN, YEAR_MAX)?;
    let p = whole_arg(FN_RREO, "period", "siconfi.R4", period, 1, RREO_MAX)?;
    let e = whole_arg(FN_RREO, "entityCode", "siconfi.R4", entity_code, ENTITY_MIN, ENTITY_MAX)?;
    let stmt = match options.statement_type {
        StatementType::Standard => "RREO",
        StatementType::Simplified => "RREO Simplificado",
    };
    let mut path = format!(
        "{PREFIX}/rreo?an_exercicio={y}&nr_periodo={p}&co_tipo_demonstrativo={}&id_ente={e}",
        encode_value(stmt)
    );
    if let Some(a) = annex {
        let _ = write!(path, "&no_anexo={}", encode_value(&a));
    }
    let rows = fetch_all(&client, FN_RREO, &path)?;
    rows.into_iter()
        .map(|raw| {
            let r: RawRreo = client.read(raw.get())?;
            Ok(RreoEntry {
                year: text::whole(&client, &r.exercicio)?,
                statement_type: r.demonstrativo,
                period: text::whole(&client, &r.periodo)?,
                periodicity: r.periodicidade,
                institution: r.instituicao,
                ibge_code: text::whole(&client, &r.cod_ibge)?,
                uf: r.uf,
                population: text::whole(&client, &r.populacao)?,
                annex: r.anexo,
                sphere: r.esfera,
                label: r.rotulo,
                column: r.coluna,
                account_code: r.cod_conta,
                account: r.conta,
                value: text::decimal(&client, &r.valor)?,
            })
        })
        .collect()
}

/// Queries rows from the Fiscal Management Report (`/rgf`).
///
/// # Errors
///
/// Returns `InvalidArgument` for out-of-range arguments, or network/upstream errors.
pub fn get_rgf(
    year: i64,
    period: i64,
    entity_code: i64,
    power: &str,
) -> Result<Vec<RgfEntry>, ApiError> {
    get_rgf_with(year, period, entity_code, power, GetRgfOptions::default())
}

/// [`get_rgf`] with options.
///
/// # Errors
///
/// Same as [`get_rgf`], plus `InvalidArgument` for invalid options.
pub fn get_rgf_with(
    year: i64,
    period: i64,
    entity_code: i64,
    power: &str,
    options: GetRgfOptions,
) -> Result<Vec<RgfEntry>, ApiError> {
    let client = Client::new(
        FN_RGF,
        BASE_URL,
        ClientOptions {
            base_url: options.base_url,
            timeout: options.timeout,
            user_agent: options.user_agent,
        },
    )?;
    let annex = annex_opt(FN_RGF, options.annex)?;
    let (per, p_max) = match options.periodicity {
        Periodicity::Quadrimestral => ("Q", RGF_Q_MAX),
        Periodicity::Semestral => ("S", RGF_S_MAX),
    };
    let stmt = match options.statement_type {
        StatementType::Standard => "RGF",
        StatementType::Simplified => "RGF Simplificado",
    };
    let y = whole_arg(FN_RGF, "year", "siconfi.R5", year, YEAR_MIN, YEAR_MAX)?;
    let p = whole_arg(FN_RGF, "period", "siconfi.R5", period, 1, p_max)?;
    let e = whole_arg(FN_RGF, "entityCode", "siconfi.R5", entity_code, ENTITY_MIN, ENTITY_MAX)?;
    let pw = power_arg(power)?;
    let mut path = format!(
        "{PREFIX}/rgf?an_exercicio={y}&in_periodicidade={per}&nr_periodo={p}&co_tipo_demonstrativo={}&co_poder={pw}&id_ente={e}",
        encode_value(stmt)
    );
    if let Some(a) = annex {
        let _ = write!(path, "&no_anexo={}", encode_value(&a));
    }
    let rows = fetch_all(&client, FN_RGF, &path)?;
    rows.into_iter()
        .map(|raw| {
            let r: RawRgf = client.read(raw.get())?;
            Ok(RgfEntry {
                year: text::whole(&client, &r.exercicio)?,
                period: text::whole(&client, &r.periodo)?,
                periodicity: r.periodicidade,
                institution: r.instituicao,
                ibge_code: text::whole(&client, &r.cod_ibge)?,
                uf: r.uf,
                power: r.co_poder,
                population: text::whole(&client, &r.populacao)?,
                annex: r.anexo,
                sphere: r.esfera,
                label: r.rotulo,
                column: r.coluna,
                account_code: r.cod_conta,
                account: r.conta,
                value: text::decimal(&client, &r.valor)?,
            })
        })
        .collect()
}

/// Queries rows from the Annual Accounts Statement (`/dca`).
///
/// # Errors
///
/// Returns `InvalidArgument` for out-of-range arguments, or network/upstream errors.
pub fn get_dca(year: i64, entity_code: i64) -> Result<Vec<DcaEntry>, ApiError> {
    get_dca_with(year, entity_code, GetDcaOptions::default())
}

/// [`get_dca`] with options.
///
/// # Errors
///
/// Same as [`get_dca`], plus `InvalidArgument` for invalid options.
pub fn get_dca_with(
    year: i64,
    entity_code: i64,
    options: GetDcaOptions,
) -> Result<Vec<DcaEntry>, ApiError> {
    let client = Client::new(
        FN_DCA,
        BASE_URL,
        ClientOptions {
            base_url: options.base_url,
            timeout: options.timeout,
            user_agent: options.user_agent,
        },
    )?;
    let annex = annex_opt(FN_DCA, options.annex)?;
    let y = whole_arg(FN_DCA, "year", "siconfi.R6", year, YEAR_MIN, YEAR_MAX)?;
    let e = whole_arg(FN_DCA, "entityCode", "siconfi.R6", entity_code, ENTITY_MIN, ENTITY_MAX)?;
    let mut path = format!("{PREFIX}/dca?an_exercicio={y}&id_ente={e}");
    if let Some(a) = annex {
        let _ = write!(path, "&no_anexo={}", encode_value(&a));
    }
    let rows = fetch_all(&client, FN_DCA, &path)?;
    rows.into_iter()
        .map(|raw| {
            let r: RawDca = client.read(raw.get())?;
            Ok(DcaEntry {
                year: text::whole(&client, &r.exercicio)?,
                institution: r.instituicao,
                ibge_code: text::whole(&client, &r.cod_ibge)?,
                uf: r.uf,
                annex: r.anexo,
                label: r.rotulo,
                column: r.coluna,
                account_code: r.cod_conta,
                account: r.conta,
                value: text::decimal(&client, &r.valor)?,
                population: text::whole(&client, &r.populacao)?,
            })
        })
        .collect()
}
