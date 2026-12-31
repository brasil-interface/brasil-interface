//! Câmara dos Deputados Dados Abertos API v2 client (`camara.R1`-`camara.R10`).

use std::collections::HashMap;

use serde::Deserialize;
use serde::de::IgnoredAny;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, text};

const BASE_URL: &str = "https://dadosabertos.camara.leg.br";
const MAX_ID: i64 = 9_007_199_254_740_991;
const MIN_YEAR: i64 = 1900;
const MAX_YEAR: i64 = 2199;

/// One federal deputy row from `GET /api/v2/deputados` (`camara.R5`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeputySummary {
    /// Deputy identifier.
    pub id: i64,
    /// Parliamentary name.
    pub name: String,
    /// Party acronym.
    pub party: String,
    /// State UF code.
    pub uf: String,
    /// Legislature identifier.
    pub legislature: i64,
    /// Official photo URL, or none.
    pub photo: Option<String>,
    /// Official institutional email, or none.
    pub email: Option<String>,
}

/// Public details of one deputy from `GET /api/v2/deputados/{deputyId}` (`camara.R6`, DEC-501).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Deputy {
    /// Deputy identifier.
    pub id: i64,
    /// Parliamentary name.
    pub name: String,
    /// Civil name.
    pub civil_name: String,
    /// Party acronym.
    pub party: String,
    /// State UF code.
    pub uf: String,
    /// Legislature identifier.
    pub legislature: i64,
    /// Mandate status, or none.
    pub status: Option<String>,
    /// Official institutional email, or none.
    pub email: Option<String>,
    /// Official photo URL, or none.
    pub photo: Option<String>,
    /// Education level, or none.
    pub education: Option<String>,
    /// Birth UF code, or none.
    pub birth_uf: Option<String>,
    /// Birth municipality, or none.
    pub birth_city: Option<String>,
    /// Website URL, or none.
    pub website: Option<String>,
}

/// One legislative bill row from `GET /api/v2/proposicoes` (`camara.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BillSummary {
    /// Bill identifier.
    pub id: i64,
    /// Bill type acronym (e.g. `PEC`, `PL`).
    pub bill_type: String,
    /// Numeric bill type code.
    pub type_code: i64,
    /// Bill number.
    pub number: i64,
    /// Bill year.
    pub year: i64,
    /// Short summary (`ementa`).
    pub summary: String,
    /// Presentation timestamp, or none.
    pub presented_at: Option<String>,
}

/// One page of legislative bills from `GET /api/v2/proposicoes` (`camara.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BillPage {
    /// Bills on this page, in service order.
    pub items: Vec<BillSummary>,
    /// True when the API reply includes a `next` link.
    pub has_more: bool,
}

/// Public details of one legislative bill from `GET /api/v2/proposicoes/{billId}` (`camara.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Bill {
    /// Bill identifier.
    pub id: i64,
    /// Bill type acronym (e.g. `PEC`, `PL`).
    pub bill_type: String,
    /// Numeric bill type code.
    pub type_code: i64,
    /// Bill number.
    pub number: i64,
    /// Bill year.
    pub year: i64,
    /// Short summary (`ementa`).
    pub summary: String,
    /// Presentation timestamp, or none.
    pub presented_at: Option<String>,
    /// Full description of the bill type, or none.
    pub type_description: Option<String>,
    /// Detailed summary, or none.
    pub detailed_summary: Option<String>,
    /// Keywords, or none.
    pub keywords: Option<String>,
    /// Current status description, or none.
    pub status: Option<String>,
    /// Current body acronym, or none.
    pub status_body: Option<String>,
    /// Full text URL, or none.
    pub full_text: Option<String>,
}

#[derive(Deserialize)]
struct Envelope<T> {
    dados: T,
}

#[derive(Deserialize)]
struct RawDeputySummary {
    id: Box<RawValue>,
    nome: String,
    #[serde(rename = "siglaPartido")]
    sigla_partido: String,
    #[serde(rename = "siglaUf")]
    sigla_uf: String,
    #[serde(rename = "idLegislatura")]
    id_legislatura: Box<RawValue>,
    #[serde(rename = "urlFoto")]
    url_foto: Box<RawValue>,
    email: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawCabinet {
    email: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawDeputyStatus {
    nome: String,
    #[serde(rename = "siglaPartido")]
    sigla_partido: String,
    #[serde(rename = "siglaUf")]
    sigla_uf: String,
    #[serde(rename = "idLegislatura")]
    id_legislatura: Box<RawValue>,
    situacao: Box<RawValue>,
    email: Box<RawValue>,
    #[serde(rename = "urlFoto")]
    url_foto: Box<RawValue>,
    gabinete: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawDeputy {
    id: Box<RawValue>,
    #[serde(rename = "nomeCivil")]
    nome_civil: String,
    #[serde(rename = "ultimoStatus")]
    ultimo_status: RawDeputyStatus,
    escolaridade: Box<RawValue>,
    #[serde(rename = "ufNascimento")]
    uf_nascimento: Box<RawValue>,
    #[serde(rename = "municipioNascimento")]
    municipio_nascimento: Box<RawValue>,
    #[serde(rename = "urlWebsite")]
    url_website: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawBillSummary {
    id: Box<RawValue>,
    #[serde(rename = "siglaTipo")]
    sigla_tipo: String,
    #[serde(rename = "codTipo")]
    cod_tipo: Box<RawValue>,
    numero: Box<RawValue>,
    ano: Box<RawValue>,
    ementa: String,
    #[serde(rename = "dataApresentacao")]
    data_apresentacao: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawBillStatus {
    #[serde(rename = "descricaoSituacao")]
    descricao_situacao: Box<RawValue>,
    #[serde(rename = "siglaOrgao")]
    sigla_orgao: Box<RawValue>,
}

#[derive(Deserialize)]
struct RawBill {
    id: Box<RawValue>,
    #[serde(rename = "siglaTipo")]
    sigla_tipo: String,
    #[serde(rename = "codTipo")]
    cod_tipo: Box<RawValue>,
    numero: Box<RawValue>,
    ano: Box<RawValue>,
    ementa: String,
    #[serde(rename = "dataApresentacao")]
    data_apresentacao: Box<RawValue>,
    #[serde(rename = "descricaoTipo")]
    descricao_tipo: Box<RawValue>,
    #[serde(rename = "ementaDetalhada")]
    ementa_detalhada: Box<RawValue>,
    keywords: Box<RawValue>,
    #[serde(rename = "statusProposicao")]
    status_proposicao: Box<RawValue>,
    #[serde(rename = "urlInteiroTeor")]
    url_inteiro_teor: Box<RawValue>,
}

fn check_int_arg(
    function: &'static str,
    field: &'static str,
    value: i64,
    lo: i64,
    hi: i64,
    rule: &'static str,
) -> Result<i64, ApiError> {
    if !(lo..=hi).contains(&value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            field,
            rule,
            "argument out of range",
        ));
    }
    Ok(value)
}

fn check_bill_type(function: &'static str, value: &str) -> Result<String, ApiError> {
    if !text::within_cap(value) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "billType",
            "camara.R3",
            "billType has more than 256 code points",
        ));
    }
    let upper = value.trim().to_ascii_uppercase();
    if upper.is_empty() || upper.len() > 10 || !upper.bytes().all(|b| b.is_ascii_uppercase()) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            function,
            "billType",
            "camara.R3",
            "billType must be 1 to 10 ASCII letters",
        ));
    }
    Ok(upper)
}

fn check_int_field(client: &Client, raw: &RawValue, lo: i64) -> Result<i64, ApiError> {
    let value = text::whole(client, raw)?;
    if value < lo {
        return Err(client.error(ApiErrorKind::Upstream, "integer out of range"));
    }
    Ok(value)
}

fn deputy_summary(client: &Client, r: RawDeputySummary) -> Result<DeputySummary, ApiError> {
    Ok(DeputySummary {
        id: check_int_field(client, &r.id, 1)?,
        name: r.nome,
        party: r.sigla_partido,
        uf: r.sigla_uf,
        legislature: check_int_field(client, &r.id_legislatura, 0)?,
        photo: text::optional_text(client, &r.url_foto)?,
        email: text::optional_text(client, &r.email)?,
    })
}

fn deputy_detail(client: &Client, r: RawDeputy) -> Result<Deputy, ApiError> {
    let s = r.ultimo_status;
    let mut email = text::optional_text(client, &s.email)?;
    if s.gabinete.get() != "null" {
        // The e-mail of the cabinet is read only when the deputy has none, but the cabinet is an object either way.
        if email.is_some() {
            client.read::<HashMap<String, IgnoredAny>>(s.gabinete.get())?;
        } else {
            let cabinet: RawCabinet = client.read(s.gabinete.get())?;
            email = text::optional_text(client, &cabinet.email)?;
        }
    }
    Ok(Deputy {
        id: check_int_field(client, &r.id, 1)?,
        name: s.nome,
        civil_name: r.nome_civil,
        party: s.sigla_partido,
        uf: s.sigla_uf,
        legislature: check_int_field(client, &s.id_legislatura, 0)?,
        status: text::optional_text(client, &s.situacao)?,
        email,
        photo: text::optional_text(client, &s.url_foto)?,
        education: text::optional_text(client, &r.escolaridade)?,
        birth_uf: text::optional_text(client, &r.uf_nascimento)?,
        birth_city: text::optional_text(client, &r.municipio_nascimento)?,
        website: text::optional_text(client, &r.url_website)?,
    })
}

fn bill_summary(client: &Client, r: RawBillSummary) -> Result<BillSummary, ApiError> {
    Ok(BillSummary {
        id: check_int_field(client, &r.id, 1)?,
        bill_type: r.sigla_tipo,
        type_code: check_int_field(client, &r.cod_tipo, 0)?,
        number: check_int_field(client, &r.numero, 0)?,
        year: check_int_field(client, &r.ano, 0)?,
        summary: r.ementa,
        presented_at: text::optional_text(client, &r.data_apresentacao)?,
    })
}

fn bill_detail(client: &Client, r: RawBill) -> Result<Bill, ApiError> {
    let proc_status: Option<RawBillStatus> = if r.status_proposicao.get() == "null" {
        None
    } else {
        Some(client.read(r.status_proposicao.get())?)
    };
    let (status, status_body) = match proc_status {
        Some(p) => (
            text::optional_text(client, &p.descricao_situacao)?,
            text::optional_text(client, &p.sigla_orgao)?,
        ),
        None => (None, None),
    };
    Ok(Bill {
        id: check_int_field(client, &r.id, 1)?,
        bill_type: r.sigla_tipo,
        type_code: check_int_field(client, &r.cod_tipo, 0)?,
        number: check_int_field(client, &r.numero, 0)?,
        year: check_int_field(client, &r.ano, 0)?,
        summary: r.ementa,
        presented_at: text::optional_text(client, &r.data_apresentacao)?,
        type_description: text::optional_text(client, &r.descricao_tipo)?,
        detailed_summary: text::optional_text(client, &r.ementa_detalhada)?,
        keywords: text::optional_text(client, &r.keywords)?,
        status,
        status_body,
        full_text: text::optional_text(client, &r.url_inteiro_teor)?,
    })
}

/// List federal deputies of one UF (up to 100 per call).
///
/// # Errors
///
/// `InvalidArgument` for an unknown UF, else the kinds of C-ERR-2.
pub fn list_deputies(uf: &str) -> Result<Vec<DeputySummary>, ApiError> {
    list_deputies_with(uf, ClientOptions::default())
}

/// [`list_deputies`] with options.
///
/// # Errors
///
/// As [`list_deputies`], and `InvalidArgument` for a bad option.
pub fn list_deputies_with(
    uf: &str,
    options: ClientOptions,
) -> Result<Vec<DeputySummary>, ApiError> {
    const FN: &str = "camara.listDeputies";
    let client = Client::new(FN, BASE_URL, options)?;
    let code = text::uf_of(FN, uf)?;
    let path = format!("/api/v2/deputados?siglaUf={code}&itens=100&ordem=ASC&ordenarPor=nome");
    let body = client.get_body_or_404(&path, None, "camara.R8")?;
    let env: Envelope<Vec<RawDeputySummary>> = client.read(&body)?;
    env.dados
        .into_iter()
        .map(|row| deputy_summary(&client, row))
        .collect()
}

/// Public details of one deputy by id, or `None` on HTTP 404.
///
/// # Errors
///
/// `InvalidArgument` for an id outside `1..=2^53-1`, else the kinds of C-ERR-2.
pub fn get_deputy(deputy_id: i64) -> Result<Option<Deputy>, ApiError> {
    get_deputy_with(deputy_id, ClientOptions::default())
}

/// [`get_deputy`] with options.
///
/// # Errors
///
/// As [`get_deputy`], and `InvalidArgument` for a bad option.
pub fn get_deputy_with(deputy_id: i64, options: ClientOptions) -> Result<Option<Deputy>, ApiError> {
    const FN: &str = "camara.getDeputy";
    let client = Client::new(FN, BASE_URL, options)?;
    let id = check_int_arg(FN, "deputyId", deputy_id, 1, MAX_ID, "camara.R2")?;
    let reply = client.get(&format!("/api/v2/deputados/{id}"), None)?;
    if reply.not_found {
        return Ok(None);
    }
    let env: Envelope<RawDeputy> = client.read(&reply.body)?;
    deputy_detail(&client, env.dados).map(Some)
}

#[derive(Deserialize)]
struct RawLink {
    rel: String,
}

#[derive(Deserialize)]
struct PagedEnvelope<T> {
    dados: T,
    links: Vec<RawLink>,
}

/// List one page of legislative bills by type code, year and page (up to 100 per call).
///
/// # Errors
///
/// `InvalidArgument` for an invalid bill type, year outside `1900..=2199`, or page outside
/// `1..=2^53-1`, else C-ERR-2.
pub fn list_bills(bill_type: &str, year: i64, page: i64) -> Result<BillPage, ApiError> {
    list_bills_with(bill_type, year, page, ClientOptions::default())
}

/// [`list_bills`] with options.
///
/// # Errors
///
/// As [`list_bills`], and `InvalidArgument` for a bad option.
pub fn list_bills_with(
    bill_type: &str,
    year: i64,
    page: i64,
    options: ClientOptions,
) -> Result<BillPage, ApiError> {
    const FN: &str = "camara.listBills";
    let client = Client::new(FN, BASE_URL, options)?;
    let kind = check_bill_type(FN, bill_type)?;
    let valid_year = check_int_arg(FN, "year", year, MIN_YEAR, MAX_YEAR, "camara.R3")?;
    let valid_page = check_int_arg(FN, "page", page, 1, MAX_ID, "camara.R3")?;
    let path = format!(
        "/api/v2/proposicoes?siglaTipo={kind}&ano={valid_year}&pagina={valid_page}&itens=100&ordem=ASC&ordenarPor=id"
    );
    let body = client.get_body_or_404(&path, None, "camara.R8")?;
    let env: PagedEnvelope<Vec<RawBillSummary>> = client.read(&body)?;
    let items = env
        .dados
        .into_iter()
        .map(|row| bill_summary(&client, row))
        .collect::<Result<Vec<_>, _>>()?;
    let has_more = env.links.iter().any(|link| link.rel == "next");
    Ok(BillPage { items, has_more })
}

/// Public details of one legislative bill by id, or `None` on HTTP 404.
///
/// # Errors
///
/// `InvalidArgument` for an id outside `1..=2^53-1`, else the kinds of C-ERR-2.
pub fn get_bill(bill_id: i64) -> Result<Option<Bill>, ApiError> {
    get_bill_with(bill_id, ClientOptions::default())
}

/// [`get_bill`] with options.
///
/// # Errors
///
/// As [`get_bill`], and `InvalidArgument` for a bad option.
pub fn get_bill_with(bill_id: i64, options: ClientOptions) -> Result<Option<Bill>, ApiError> {
    const FN: &str = "camara.getBill";
    let client = Client::new(FN, BASE_URL, options)?;
    let id = check_int_arg(FN, "billId", bill_id, 1, MAX_ID, "camara.R2")?;
    let reply = client.get(&format!("/api/v2/proposicoes/{id}"), None)?;
    if reply.not_found {
        return Ok(None);
    }
    let env: Envelope<RawBill> = client.read(&reply.body)?;
    bill_detail(&client, env.dados).map(Some)
}

#[cfg(test)]
mod tests;
