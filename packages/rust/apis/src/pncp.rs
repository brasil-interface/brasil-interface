//! PNCP (Portal Nacional de Contratações Públicas) public API client (`pncp.R1`-`pncp.R9`).
//!
//! Endpoint discovery referenced `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code was copied.

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::{Client, Refusal};
use crate::{ApiError, ApiErrorKind, ClientOptions, calendar, text};

const LIST_FN: &str = "pncp.listTenders";
const ORGAN_FN: &str = "pncp.getOrgan";
const BASE_URL: &str = "https://pncp.gov.br";
const ISO: &str = "yyyy-mm-dd";
const PAGE_SIZE: i64 = 10;
const MODALITY_MAX: i64 = 9999;
const WHOLE_MAX: i64 = (1_i64 << 53) - 1;
const CNPJ_LEN: usize = 14;

/// Query parameters for [`list_tenders`] (`pncp.R2`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TenderQuery {
    /// Publication start date as ISO `YYYY-MM-DD`.
    pub start_date: String,
    /// Publication end date as ISO `YYYY-MM-DD` (must be >= `start_date`).
    pub end_date: String,
    /// PNCP procurement modality code (`1` to `9999`).
    pub modality: i64,
    /// Optional 1-based page number (defaults to `1`).
    pub page: Option<i64>,
}

/// Public procurement notice summary returned by [`list_tenders`] (`pncp.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Tender {
    /// Unique PNCP control number.
    pub control_number: String,
    /// Purchase number.
    pub purchase_number: String,
    /// Purchase year.
    pub year: i64,
    /// Optional administrative process identifier.
    pub process: Option<String>,
    /// Contracting organ CNPJ.
    pub organ_cnpj: String,
    /// Contracting organ legal name.
    pub organ_name: String,
    /// Contracting unit name.
    pub unit_name: String,
    /// Municipality name.
    pub municipality: String,
    /// State abbreviation (UF).
    pub uf: String,
    /// Modality code.
    pub modality_id: i64,
    /// Modality display name.
    pub modality_name: String,
    /// Publication status name.
    pub status: String,
    /// Procurement object description.
    pub description: String,
    /// Optional estimated total amount as decimal string.
    pub estimated_total: Option<String>,
    /// Publication timestamp string.
    pub published_at: String,
}

/// One page of [`Tender`] notices (`pncp.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TenderPage {
    /// Notices in service order.
    pub items: Vec<Tender>,
    /// Whether another page exists after this one.
    pub has_more: bool,
}

/// Public government organ metadata returned by [`get_organ`] (`pncp.R6`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Organ {
    /// 14-digit CNPJ.
    pub cnpj: String,
    /// Legal name (`razaoSocial`).
    pub legal_name: String,
    /// Optional trade name (`nomeFantasia`).
    pub trade_name: Option<String>,
    /// Optional legal nature code.
    pub legal_nature_code: Option<String>,
    /// Optional legal nature description.
    pub legal_nature: Option<String>,
    /// Optional government sphere code.
    pub sphere: Option<String>,
    /// Optional branch/power code.
    pub power: Option<String>,
    /// Optional registration status.
    pub status: Option<String>,
    /// Whether the organ is active.
    pub active: bool,
    /// Whether the organ record is validated.
    pub validated: bool,
}

#[derive(Deserialize)]
struct TenderPageWire {
    data: Vec<TenderWire>,
    #[serde(rename = "paginasRestantes")]
    remaining: Option<Box<RawValue>>,
    #[serde(rename = "numeroPagina")]
    page_number: Option<Box<RawValue>>,
    #[serde(rename = "totalPaginas")]
    total_pages: Option<Box<RawValue>>,
}

#[derive(Deserialize)]
struct OrganEntityWire {
    cnpj: String,
    #[serde(rename = "razaoSocial")]
    legal_name: String,
}

#[derive(Deserialize)]
struct UnitWire {
    #[serde(rename = "nomeUnidade")]
    unit_name: String,
    #[serde(rename = "municipioNome")]
    municipality: String,
    #[serde(rename = "ufSigla")]
    uf: String,
}

#[derive(Deserialize)]
struct TenderWire {
    #[serde(rename = "numeroControlePNCP")]
    control_number: String,
    #[serde(rename = "numeroCompra")]
    purchase_number: String,
    #[serde(rename = "anoCompra")]
    year: Box<RawValue>,
    #[serde(rename = "processo", default)]
    process: Option<String>,
    #[serde(rename = "orgaoEntidade")]
    organ: OrganEntityWire,
    #[serde(rename = "unidadeOrgao")]
    unit: UnitWire,
    #[serde(rename = "modalidadeId")]
    modality_id: Box<RawValue>,
    #[serde(rename = "modalidadeNome")]
    modality_name: String,
    #[serde(rename = "situacaoCompraNome")]
    status: String,
    #[serde(rename = "objetoCompra")]
    object: String,
    #[serde(rename = "valorTotalEstimado", default)]
    estimated_total: Option<Box<RawValue>>,
    #[serde(rename = "dataPublicacaoPncp")]
    published_at: String,
}

#[derive(Deserialize)]
struct OrganWire {
    cnpj: String,
    #[serde(rename = "razaoSocial")]
    legal_name: String,
    #[serde(rename = "nomeFantasia", default)]
    trade_name: Option<String>,
    #[serde(rename = "codigoNaturezaJuridica", default)]
    legal_nature_code: Option<String>,
    #[serde(rename = "descricaoNaturezaJuridica", default)]
    legal_nature: Option<String>,
    #[serde(rename = "esferaId", default)]
    sphere: Option<String>,
    #[serde(rename = "poderId", default)]
    power: Option<String>,
    #[serde(rename = "situacaoCadastral", default)]
    status: Option<String>,
    #[serde(rename = "statusAtivo")]
    active: bool,
    #[serde(rename = "validado")]
    validated: bool,
}

fn bad_query(kind: ApiErrorKind, field: &'static str, message: &str) -> ApiError {
    ApiError::refused(kind, LIST_FN, field, "pncp.R2", message)
}

fn parse_query(query: &TenderQuery) -> Result<(String, String, i64, i64), ApiError> {
    let start = calendar::parse(ISO, &query.start_date)
        .ok_or_else(|| bad_query(ApiErrorKind::InvalidInput, "startDate", "bad startDate"))?;
    let end = calendar::parse(ISO, &query.end_date)
        .ok_or_else(|| bad_query(ApiErrorKind::InvalidInput, "endDate", "bad endDate"))?;
    if !(1..=MODALITY_MAX).contains(&query.modality) {
        return Err(bad_query(
            ApiErrorKind::InvalidArgument,
            "modality",
            "modality must be in [1, 9999]",
        ));
    }
    let page = query.page.unwrap_or(1);
    if !(1..=WHOLE_MAX).contains(&page) {
        return Err(bad_query(
            ApiErrorKind::InvalidArgument,
            "page",
            "page must be in [1, 2^53 - 1]",
        ));
    }
    if start > end {
        return Err(bad_query(
            ApiErrorKind::InvalidArgument,
            "endDate",
            "endDate must be on or after startDate",
        ));
    }
    let (sy, sm, sd) = calendar::civil(start);
    let (ey, em, ed) = calendar::civil(end);
    Ok((
        format!("{sy:04}{sm:02}{sd:02}"),
        format!("{ey:04}{em:02}{ed:02}"),
        query.modality,
        page,
    ))
}

fn cnpj_of(value: &str) -> Result<String, ApiError> {
    let err = |msg| {
        ApiError::refused(
            ApiErrorKind::InvalidArgument,
            ORGAN_FN,
            "cnpj",
            "pncp.R5",
            msg,
        )
    };
    if !text::within_cap(value) {
        return Err(err("cnpj has more than 256 code points"));
    }
    let digits: String = value
        .trim()
        .chars()
        .filter(|c| !matches!(c, '.' | '/' | '-' | ' '))
        .collect();
    if digits.len() != CNPJ_LEN
        || !digits.bytes().take(12).all(|b| b.is_ascii_alphanumeric())
        || !digits.bytes().skip(12).all(|b| b.is_ascii_digit())
    {
        return Err(err("cnpj must be 12 alphanumeric characters and 2 digits"));
    }
    Ok(digits.to_ascii_uppercase())
}

fn whole_of(fn_name: &'static str, raw: &RawValue) -> Result<i64, ApiError> {
    let s = raw.get();
    if !s.bytes().all(|b| b.is_ascii_digit()) || s.is_empty() {
        return Err(ApiError::new(
            ApiErrorKind::Upstream,
            fn_name,
            "C-ERR-2",
            "expected non-negative integer",
        ));
    }
    let value = s.parse::<i64>().map_err(|_| {
        ApiError::new(
            ApiErrorKind::Upstream,
            fn_name,
            "C-ERR-2",
            "integer out of range",
        )
    })?;
    if value > WHOLE_MAX {
        return Err(ApiError::new(
            ApiErrorKind::Upstream,
            fn_name,
            "C-ERR-2",
            "integer out of safe range",
        ));
    }
    Ok(value)
}

fn has_more_of(wire: &TenderPageWire) -> Result<bool, ApiError> {
    if let Some(rem) = &wire.remaining {
        return Ok(whole_of(LIST_FN, rem)? > 0);
    }
    match (&wire.page_number, &wire.total_pages) {
        (Some(page), Some(total)) => Ok(whole_of(LIST_FN, page)? < whole_of(LIST_FN, total)?),
        _ => Err(ApiError::new(
            ApiErrorKind::Upstream,
            LIST_FN,
            "C-ERR-2",
            "missing pagination counters",
        )),
    }
}

/// Lists one page of public procurement notices published on PNCP (`pncp.R1`-`pncp.R4`).
///
/// # Errors
///
/// `InvalidArgument` or `InvalidInput` for a bad query before any request; else the kinds of C-ERR-2.
pub fn list_tenders(query: &TenderQuery) -> Result<TenderPage, ApiError> {
    list_tenders_with(query, ClientOptions::default())
}

/// [`list_tenders`] with options.
///
/// # Errors
///
/// As [`list_tenders`], and `InvalidArgument` for a bad option. The options are checked first.
pub fn list_tenders_with(
    query: &TenderQuery,
    options: ClientOptions,
) -> Result<TenderPage, ApiError> {
    let client = Client::new(LIST_FN, BASE_URL, options)?;
    let (start, end, modality, page) = parse_query(query)?;
    let path = format!(
        "/api/consulta/v1/contratacoes/publicacao?dataInicial={start}&dataFinal={end}&codigoModalidadeContratacao={modality}&pagina={page}&tamanhoPagina={PAGE_SIZE}"
    );
    let reply = client.get(&path, None)?;
    if reply.status == 404 {
        return Err(ApiError::new(
            ApiErrorKind::NotFound,
            LIST_FN,
            "pncp.R7",
            "pncp.listTenders: HTTP 404",
        ));
    }
    if reply.status == 204 {
        return Ok(TenderPage {
            items: Vec::new(),
            has_more: false,
        });
    }
    let wire: TenderPageWire = client.read(&reply.body)?;
    let has_more = has_more_of(&wire)?;
    let mut items = Vec::with_capacity(wire.data.len());
    for row in wire.data {
        let estimated_total = match row.estimated_total {
            Some(ref raw) => Some(text::decimal(&client, raw)?),
            None => None,
        };
        items.push(Tender {
            control_number: row.control_number,
            purchase_number: row.purchase_number,
            year: whole_of(LIST_FN, &row.year)?,
            process: row.process,
            organ_cnpj: row.organ.cnpj,
            organ_name: row.organ.legal_name,
            unit_name: row.unit.unit_name,
            municipality: row.unit.municipality,
            uf: row.unit.uf,
            modality_id: whole_of(LIST_FN, &row.modality_id)?,
            modality_name: row.modality_name,
            status: row.status,
            description: row.object,
            estimated_total,
            published_at: row.published_at,
        });
    }
    Ok(TenderPage { items, has_more })
}

/// Looks up public metadata for a government organ by CNPJ on PNCP (`pncp.R5`, `pncp.R6`).
///
/// # Errors
///
/// `InvalidArgument` for a malformed CNPJ before any request; `InvalidInput` on HTTP 400; else C-ERR-2.
pub fn get_organ(cnpj: &str) -> Result<Option<Organ>, ApiError> {
    get_organ_with(cnpj, ClientOptions::default())
}

/// [`get_organ`] with options.
///
/// # Errors
///
/// As [`get_organ`], and `InvalidArgument` for a bad option. The options are checked first.
pub fn get_organ_with(cnpj: &str, options: ClientOptions) -> Result<Option<Organ>, ApiError> {
    let client = Client::new(ORGAN_FN, BASE_URL, options)?;
    let digits = cnpj_of(cnpj)?;
    let refusal = Refusal {
        field: "cnpj",
        rule: "pncp.R5",
    };
    let reply = client.get(&format!("/api/pncp/v1/orgaos/{digits}"), Some(refusal))?;
    if reply.status == 404 {
        return Ok(None);
    }
    let wire: OrganWire = client.read(&reply.body)?;
    Ok(Some(Organ {
        cnpj: wire.cnpj,
        legal_name: wire.legal_name,
        trade_name: wire.trade_name,
        legal_nature_code: wire.legal_nature_code,
        legal_nature: wire.legal_nature,
        sphere: wire.sphere,
        power: wire.power,
        status: wire.status,
        active: wire.active,
        validated: wire.validated,
    }))
}

#[cfg(test)]
#[path = "pncp_tests.rs"]
mod tests;
