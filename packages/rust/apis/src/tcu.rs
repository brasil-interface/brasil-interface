//! TCU Open Data: public rulings and debarred legal entities (`tcu.R1`-`tcu.R9`).

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, calendar, text};

const FN_RULINGS: &str = "tcu.listRulings";
const FN_DEBARRED: &str = "tcu.listDebarredCompanies";
const RULINGS_BASE: &str = "https://dados-abertos.apps.tcu.gov.br";
const RULINGS_PATH: &str = "/api/acordao/recupera-acordaos";
const DEBARRED_BASE: &str = "https://certidoes.apps.tcu.gov.br";
const DEBARRED_PATH: &str = "/api/publico/responsaveis-inidoneos";
const MAX_OFFSET: i64 = 9_007_199_254_740_991;
const MAX_LIMIT: i64 = 100;
const BR_DATE: &str = "dd/mm/yyyy";

/// One public TCU ruling (`acórdão`, `tcu.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Ruling {
    /// Unique ruling key in TCU's database.
    pub key: String,
    /// Ruling type (e.g. `ACÓRDÃO DE RELAÇÃO`).
    pub r#type: String,
    /// Year the ruling was issued.
    pub year: String,
    /// Full ruling title.
    pub title: String,
    /// Ruling number within the year.
    pub number: String,
    /// Session minutes number, when present.
    pub minutes_number: Option<String>,
    /// Judging panel (e.g. `Plenário`).
    pub panel: String,
    /// ISO session date (`YYYY-MM-DD`).
    pub session_date: String,
    /// Rapporteur minister name.
    pub rapporteur: String,
    /// Ruling status (e.g. `OFICIALIZADO`).
    pub status: String,
    /// Summary text, when present.
    pub summary: Option<String>,
    /// Editable DOC download URL, when present.
    pub file: Option<String>,
    /// PDF download URL, when present.
    pub pdf: Option<String>,
    /// Integrated jurisprudence search URL, when present.
    pub link: Option<String>,
}

/// One debarred legal entity (`CNPJ`) sanctioned by TCU (`tcu.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DebarredCompany {
    /// Formatted case number.
    pub case_number: String,
    /// Legal entity name.
    pub name: String,
    /// Formatted CNPJ, when present.
    pub cnpj: Option<String>,
    /// Municipality, when present.
    pub municipality: Option<String>,
    /// State abbreviation (UF), when present.
    pub state: Option<String>,
    /// Formatted ruling identifier.
    pub ruling_number: String,
    /// ISO ruling date (`YYYY-MM-DD`).
    pub ruling_date: String,
    /// ISO final judgment date (`YYYY-MM-DD`).
    pub final_judgment_date: String,
    /// ISO sanction end date (`YYYY-MM-DD`).
    pub sanction_end_date: String,
    /// URL to case deliberations.
    pub deliberations: String,
    /// URL to case tracking page.
    pub tracking: String,
}

#[derive(Deserialize)]
struct RawRuling {
    key: String,
    #[serde(rename = "tipo")]
    r#type: String,
    #[serde(rename = "anoAcordao")]
    year: String,
    #[serde(rename = "titulo")]
    title: String,
    #[serde(rename = "numeroAcordao")]
    number: String,
    #[serde(rename = "numeroAta")]
    minutes_number: Box<RawValue>,
    #[serde(rename = "colegiado")]
    panel: String,
    #[serde(rename = "dataSessao")]
    session_date: String,
    #[serde(rename = "relator")]
    rapporteur: String,
    #[serde(rename = "situacao")]
    status: String,
    #[serde(rename = "sumario")]
    summary: Box<RawValue>,
    #[serde(rename = "urlArquivo")]
    file_url: Box<RawValue>,
    #[serde(rename = "urlArquivoPdf")]
    pdf_url: Box<RawValue>,
    #[serde(rename = "urlAcordao")]
    url: Box<RawValue>,
}

fn obj_str(
    client: &Client,
    obj: &serde_json::Map<String, serde_json::Value>,
    name: &str,
) -> Result<String, ApiError> {
    match obj.get(name) {
        Some(serde_json::Value::String(s)) => Ok(s.clone()),
        _ => Err(client.error(ApiErrorKind::Upstream, "the reply has an unknown shape")),
    }
}

fn obj_opt_str(
    client: &Client,
    obj: &serde_json::Map<String, serde_json::Value>,
    name: &str,
) -> Result<Option<String>, ApiError> {
    match obj.get(name) {
        Some(serde_json::Value::Null) => Ok(None),
        Some(serde_json::Value::String(s)) => Ok(Some(s.clone())),
        _ => Err(client.error(ApiErrorKind::Upstream, "the reply has an unknown shape")),
    }
}

fn br_date(client: &Client, value: &str) -> Result<String, ApiError> {
    let day_num = calendar::parse(BR_DATE, value)
        .ok_or_else(|| client.error(ApiErrorKind::Upstream, "a row has an invalid date"))?;
    let (year, month, day) = calendar::civil(day_num);
    Ok(format!("{year:04}-{month:02}-{day:02}"))
}

fn ruling_of(client: &Client, row: RawRuling) -> Result<Ruling, ApiError> {
    Ok(Ruling {
        key: row.key,
        r#type: row.r#type,
        year: row.year,
        title: row.title,
        number: row.number,
        minutes_number: text::optional_text(client, &row.minutes_number)?,
        panel: row.panel,
        session_date: br_date(client, &row.session_date)?,
        rapporteur: row.rapporteur,
        status: row.status,
        summary: text::optional_text(client, &row.summary)?,
        file: text::optional_text(client, &row.file_url)?,
        pdf: text::optional_text(client, &row.pdf_url)?,
        link: text::optional_text(client, &row.url)?,
    })
}

fn debarred_of(
    client: &Client,
    item: serde_json::Value,
) -> Result<Option<DebarredCompany>, ApiError> {
    let serde_json::Value::Object(obj) = item else {
        return Err(client.error(ApiErrorKind::Upstream, "the reply has an unknown shape"));
    };
    if obj_str(client, &obj, "tipoRegistro")? != "CNPJ" {
        return Ok(None);
    }
    Ok(Some(DebarredCompany {
        case_number: obj_str(client, &obj, "numeroProcessoFormatado")?,
        name: obj_str(client, &obj, "nome")?,
        cnpj: obj_opt_str(client, &obj, "numeroRegistro")?,
        municipality: obj_opt_str(client, &obj, "municipio")?,
        state: obj_opt_str(client, &obj, "uf")?,
        ruling_number: obj_str(client, &obj, "numeroAcordaoFormatado")?,
        ruling_date: br_date(client, &obj_str(client, &obj, "dataAcordao")?)?,
        final_judgment_date: br_date(client, &obj_str(client, &obj, "dataTransitoEmJulgado")?)?,
        sanction_end_date: br_date(client, &obj_str(client, &obj, "dataFinalSancao")?)?,
        deliberations: obj_str(client, &obj, "linkDeliberacoesProcesso")?,
        tracking: obj_str(client, &obj, "linkAcompanhamentoProcesso")?,
    }))
}

/// List public TCU rulings with offset and limit pagination (`tcu.R1`-`tcu.R5`, `tcu.R9`).
///
/// # Errors
///
/// `InvalidArgument` for out-of-range `offset` or `limit`, or the kinds of C-ERR-2.
pub fn list_rulings(offset: i64, limit: i64) -> Result<Vec<Ruling>, ApiError> {
    list_rulings_with(offset, limit, ClientOptions::default())
}

/// [`list_rulings`] with options.
///
/// # Errors
///
/// As [`list_rulings`], and `InvalidArgument` for a bad option. The options are checked first.
pub fn list_rulings_with(
    offset: i64,
    limit: i64,
    options: ClientOptions,
) -> Result<Vec<Ruling>, ApiError> {
    let client = Client::new(FN_RULINGS, RULINGS_BASE, options)?;
    if !(0..=MAX_OFFSET).contains(&offset) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_RULINGS,
            "offset",
            "tcu.R1",
            "offset must be between 0 and 9007199254740991",
        ));
    }
    if !(1..=MAX_LIMIT).contains(&limit) {
        return Err(ApiError::refused(
            ApiErrorKind::InvalidArgument,
            FN_RULINGS,
            "limit",
            "tcu.R2",
            "limit must be between 1 and 100",
        ));
    }
    let path = format!("{RULINGS_PATH}?inicio={offset}&quantidade={limit}");
    let body = client.get_body_or_404(&path, None, "tcu.R5")?;
    let rows: Vec<RawRuling> = client.read(&body)?;
    rows.into_iter()
        .map(|row| ruling_of(&client, row))
        .collect()
}

/// List debarred legal entities (`CNPJ`) sanctioned by TCU via POST (`tcu.R6`-`tcu.R8`).
///
/// # Errors
///
/// The kinds of C-ERR-2.
pub fn list_debarred_companies() -> Result<Vec<DebarredCompany>, ApiError> {
    list_debarred_companies_with(ClientOptions::default())
}

/// [`list_debarred_companies`] with options.
///
/// # Errors
///
/// `InvalidArgument` for a bad option, or the kinds of C-ERR-2.
pub fn list_debarred_companies_with(
    options: ClientOptions,
) -> Result<Vec<DebarredCompany>, ApiError> {
    let client = Client::new(FN_DEBARRED, DEBARRED_BASE, options)?;
    let reply = client.post(DEBARRED_PATH, "{}")?;
    if reply.not_found {
        return Err(ApiError {
            rule: "tcu.R8",
            ..client.error(ApiErrorKind::NotFound, "HTTP 404")
        });
    }
    let rows: Vec<serde_json::Value> = client.read_untyped(&reply.body)?;
    let mut out = Vec::new();
    for row in rows {
        if let Some(company) = debarred_of(&client, row)? {
            out.push(company);
        }
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use serde_json::json;

    use super::*;

    #[test]
    fn skips_non_cnpj_rows_missing_other_keys() {
        let client = Client::new(FN_DEBARRED, DEBARRED_BASE, ClientOptions::default()).unwrap();
        assert_eq!(
            debarred_of(&client, json!({"tipoRegistro": "CPF"})).unwrap(),
            None
        );
        assert_eq!(
            debarred_of(&client, json!({"municipio": "BRASILIA"}))
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
    }

    #[test]
    fn rejects_invalid_ruling_and_debarred_shapes() {
        let client = Client::new(FN_DEBARRED, DEBARRED_BASE, ClientOptions::default()).unwrap();
        assert_eq!(
            debarred_of(&client, json!(42)).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
        assert_eq!(
            debarred_of(&client, json!({"tipoRegistro": "CNPJ"}))
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
        let obj = json!({"a": 42});
        assert_eq!(
            obj_opt_str(&client, obj.as_object().unwrap(), "a")
                .unwrap_err()
                .kind,
            ApiErrorKind::Upstream
        );
        let base_ruling = json!({
            "key": "ACORDAO-COMPLETO-0000001",
            "tipo": "ACÓRDÃO",
            "anoAcordao": "2025",
            "titulo": "Acórdão 1/2025",
            "numeroAcordao": "1",
            "numeroAta": null,
            "colegiado": "Plenário",
            "dataSessao": "2025-02-01",
            "relator": "Relator",
            "situacao": "OFICIALIZADO",
            "sumario": null,
            "urlArquivo": null,
            "urlArquivoPdf": null,
            "urlAcordao": null
        });
        let full_ruling: RawRuling = serde_json::from_value(base_ruling.clone()).unwrap();
        assert_eq!(
            ruling_of(&client, full_ruling).unwrap_err().kind,
            ApiErrorKind::Upstream
        );
        for field in [
            "numeroAta",
            "sumario",
            "urlArquivo",
            "urlArquivoPdf",
            "urlAcordao",
        ] {
            let mut row = base_ruling.clone();
            row["dataSessao"] = json!("01/02/2025");
            row[field] = json!(42);
            let parsed: RawRuling = serde_json::from_value(row).unwrap();
            assert_eq!(
                ruling_of(&client, parsed).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
        let valid_cnpj = json!({
            "tipoRegistro": "CNPJ",
            "numeroProcessoFormatado": "000.001/2025-0",
            "nome": "EMPRESA EXEMPLO",
            "numeroRegistro": "00.000.000/0001-91",
            "municipio": null,
            "uf": null,
            "numeroAcordaoFormatado": "1/2025",
            "dataAcordao": "01/02/2025",
            "dataTransitoEmJulgado": "02/03/2025",
            "dataFinalSancao": "03/04/2030",
            "linkDeliberacoesProcesso": "https://example.test/d",
            "linkAcompanhamentoProcesso": "https://example.test/t"
        });
        for field in [
            "numeroProcessoFormatado",
            "nome",
            "numeroRegistro",
            "municipio",
            "uf",
            "numeroAcordaoFormatado",
            "dataAcordao",
            "dataTransitoEmJulgado",
            "dataFinalSancao",
            "linkDeliberacoesProcesso",
            "linkAcompanhamentoProcesso",
        ] {
            let mut row = valid_cnpj.clone();
            row[field] = json!(123);
            assert_eq!(
                debarred_of(&client, row).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
        for date_field in ["dataAcordao", "dataTransitoEmJulgado", "dataFinalSancao"] {
            let mut row = valid_cnpj.clone();
            row[date_field] = json!("2025-02-01");
            assert_eq!(
                debarred_of(&client, row).unwrap_err().kind,
                ApiErrorKind::Upstream
            );
        }
    }
}
