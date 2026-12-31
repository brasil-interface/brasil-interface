//! `TransfereGov` special transfer action plans without bank data (`transferegov.R1`-`R8`).

use serde::Deserialize;
use serde_json::value::RawValue;

use crate::http::Client;
use crate::{ApiError, ApiErrorKind, ClientOptions, text};

const FUNCTION: &str = "transferegov.listActionPlans";
const BASE_URL: &str = "https://api.transferegov.gestao.gov.br";
const PATH: &str = "/transferenciasespeciais/plano_acao_especial";
const PAGE_SIZE: usize = 100;
const YEAR_MIN: i64 = 2020;
const YEAR_MAX: i64 = 9999;
const PAGE_MAX: i64 = 1_000_000;
const SELECT: &str = "id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao,uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao,ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao,sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao,codigo_emenda_parlamentar_formatado_plano_acao,codigo_descricao_areas_politicas_publicas_plano_acao,descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao,valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa";

/// Filter and paging options for [`list_action_plans`] (`DEC-666`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ActionPlanQuery {
    /// Optional action plan year (`2020..=9999`).
    pub year: Option<i64>,
    /// Optional beneficiary CNPJ (numeric or alphanumeric shape, `DEC-668`).
    pub beneficiary_cnpj: Option<String>,
    /// Optional 1-based page number (`1..=1_000_000`, default `1`).
    pub page: Option<i64>,
}

/// One special transfer action plan without bank, branch or account fields (`DEC-665`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ActionPlan {
    /// Unique identifier of the action plan.
    pub id: i64,
    /// Formatted code of the action plan.
    pub code: String,
    /// Creation year of the action plan.
    pub year: i64,
    /// Transfer modality.
    pub modality: String,
    /// Current status.
    pub status: String,
    /// Beneficiary CNPJ (unmasked).
    pub beneficiary_cnpj: String,
    /// Beneficiary name.
    pub beneficiary_name: String,
    /// Beneficiary state code (UF).
    pub beneficiary_uf: String,
    /// Name of the parliamentarian who authored the amendment.
    pub parliamentarian_name: String,
    /// Amendment year text.
    pub amendment_year: String,
    /// Parliamentarian code.
    pub parliamentarian_code: String,
    /// Amendment sequence number.
    pub amendment_sequence: i64,
    /// Amendment number.
    pub amendment_number: String,
    /// Formatted amendment code.
    pub amendment_formatted_code: String,
    /// Public policy areas description, if present.
    pub policy_areas: Option<String>,
    /// Budget description, if present.
    pub budget_description: Option<String>,
    /// Impediment reason, if present.
    pub impediment_reason: Option<String>,
    /// Current expense amount as decimal string.
    pub current_expense_amount: String,
    /// Investment amount as decimal string.
    pub investment_amount: String,
    /// Program identifier.
    pub program_id: i64,
}

/// One page of action plans with lookahead `has_more` (`DEC-667`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ActionPlanPage {
    /// Returned items (at most 100).
    pub items: Vec<ActionPlan>,
    /// `true` when upstream returned more than 100 rows.
    pub has_more: bool,
}

#[derive(Deserialize)]
struct RawRow {
    #[serde(rename = "id_plano_acao")]
    id: Box<RawValue>,
    #[serde(rename = "codigo_plano_acao")]
    code: String,
    #[serde(rename = "ano_plano_acao")]
    year: Box<RawValue>,
    #[serde(rename = "modalidade_plano_acao")]
    modality: String,
    #[serde(rename = "situacao_plano_acao")]
    status: String,
    #[serde(rename = "cnpj_beneficiario_plano_acao")]
    beneficiary_cnpj: String,
    #[serde(rename = "nome_beneficiario_plano_acao")]
    beneficiary_name: String,
    #[serde(rename = "uf_beneficiario_plano_acao")]
    beneficiary_uf: String,
    #[serde(rename = "nome_parlamentar_emenda_plano_acao")]
    parliamentarian_name: String,
    #[serde(rename = "ano_emenda_parlamentar_plano_acao")]
    amendment_year: String,
    #[serde(rename = "codigo_parlamentar_emenda_plano_acao")]
    parliamentarian_code: String,
    #[serde(rename = "sequencial_emenda_parlamentar_plano_acao")]
    amendment_sequence: Box<RawValue>,
    #[serde(rename = "numero_emenda_parlamentar_plano_acao")]
    amendment_number: String,
    #[serde(rename = "codigo_emenda_parlamentar_formatado_plano_acao")]
    amendment_formatted_code: String,
    #[serde(rename = "codigo_descricao_areas_politicas_publicas_plano_acao")]
    policy_areas: Box<RawValue>,
    #[serde(rename = "descricao_programacao_orcamentaria_plano_acao")]
    budget_description: Box<RawValue>,
    #[serde(rename = "motivo_impedimento_plano_acao")]
    impediment_reason: Box<RawValue>,
    #[serde(rename = "valor_custeio_plano_acao")]
    current_expense_amount: Box<RawValue>,
    #[serde(rename = "valor_investimento_plano_acao")]
    investment_amount: Box<RawValue>,
    #[serde(rename = "id_programa")]
    program_id: Box<RawValue>,
}

fn refuse(field: &'static str, message: &str) -> ApiError {
    ApiError::refused(
        ApiErrorKind::InvalidArgument,
        FUNCTION,
        field,
        "transferegov.R1",
        message,
    )
}

fn normalize_cnpj(value: &str) -> Result<String, ApiError> {
    if !text::within_cap(value) {
        return Err(refuse(
            "beneficiaryCnpj",
            "beneficiaryCnpj is over 256 code points",
        ));
    }
    let cleaned: String = value
        .trim()
        .bytes()
        .filter(|b| !matches!(b, b'.' | b'/' | b'-' | b' '))
        .map(|b| b.to_ascii_uppercase())
        .map(char::from)
        .collect();
    let bytes = cleaned.as_bytes();
    let valid = bytes.len() == 14
        && bytes.iter().take(12).all(u8::is_ascii_alphanumeric)
        && bytes.iter().skip(12).all(u8::is_ascii_digit);
    if !valid {
        return Err(refuse(
            "beneficiaryCnpj",
            "beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits",
        ));
    }
    Ok(cleaned)
}

fn check_query(query: &ActionPlanQuery) -> Result<(Option<i64>, Option<String>, i64), ApiError> {
    if let Some(year) = query.year
        && !(YEAR_MIN..=YEAR_MAX).contains(&year)
    {
        return Err(refuse("year", "year must be between 2020 and 9999"));
    }
    let cnpj = query
        .beneficiary_cnpj
        .as_deref()
        .map(normalize_cnpj)
        .transpose()?;
    let page = query.page.unwrap_or(1);
    if !(1..=PAGE_MAX).contains(&page) {
        return Err(refuse("page", "page must be between 1 and 1000000"));
    }
    Ok((query.year, cnpj, page))
}

fn action_plan(client: &Client, row: RawRow) -> Result<ActionPlan, ApiError> {
    Ok(ActionPlan {
        id: text::whole(client, &row.id)?,
        code: row.code,
        year: text::whole(client, &row.year)?,
        modality: row.modality,
        status: row.status,
        beneficiary_cnpj: row.beneficiary_cnpj,
        beneficiary_name: row.beneficiary_name,
        beneficiary_uf: row.beneficiary_uf,
        parliamentarian_name: row.parliamentarian_name,
        amendment_year: row.amendment_year,
        parliamentarian_code: row.parliamentarian_code,
        amendment_sequence: text::whole(client, &row.amendment_sequence)?,
        amendment_number: row.amendment_number,
        amendment_formatted_code: row.amendment_formatted_code,
        policy_areas: text::optional_text(client, &row.policy_areas)?,
        budget_description: text::optional_text(client, &row.budget_description)?,
        impediment_reason: text::optional_text(client, &row.impediment_reason)?,
        current_expense_amount: text::decimal(client, &row.current_expense_amount)?,
        investment_amount: text::decimal(client, &row.investment_amount)?,
        program_id: text::whole(client, &row.program_id)?,
    })
}

/// Lists special transfer action plans (*Emendas PIX*) without bank, branch or account fields.
///
/// # Errors
///
/// `InvalidArgument` for a bad query field, before any request. Else the kinds of C-ERR-2.
pub fn list_action_plans(query: &ActionPlanQuery) -> Result<ActionPlanPage, ApiError> {
    list_action_plans_with(query, ClientOptions::default())
}

/// [`list_action_plans`] with options.
///
/// # Errors
///
/// As [`list_action_plans`], and `InvalidArgument` for a bad option. The options are checked first.
pub fn list_action_plans_with(
    query: &ActionPlanQuery,
    options: ClientOptions,
) -> Result<ActionPlanPage, ApiError> {
    let client = Client::new(FUNCTION, BASE_URL, options)?;
    let (year, cnpj, page) = check_query(query)?;
    let mut query_parts = vec![format!("select={SELECT}")];
    if let Some(y) = year {
        query_parts.push(format!("ano_plano_acao=eq.{y}"));
    }
    if let Some(c) = cnpj {
        query_parts.push(format!("cnpj_beneficiario_plano_acao=eq.{c}"));
    }
    query_parts.push("order=id_plano_acao.asc".to_owned());
    query_parts.push(format!("limit={}", PAGE_SIZE + 1));
    query_parts.push(format!("offset={}", (page - 1) * 100));
    let path = format!("{PATH}?{}", query_parts.join("&"));
    let body = client.get_body_or_404(&path, None, "transferegov.R6")?;
    let rows: Vec<RawRow> = client.read(&body)?;
    let mut items = Vec::with_capacity(rows.len());
    for row in rows {
        items.push(action_plan(&client, row)?);
    }
    let has_more = items.len() > PAGE_SIZE;
    if has_more {
        items.truncate(PAGE_SIZE);
    }
    Ok(ActionPlanPage { items, has_more })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalizes_numeric_and_alphanumeric_cnpj() {
        assert_eq!(
            normalize_cnpj(" 11.222.333/0001-81 ").unwrap(),
            "11222333000181"
        );
        assert_eq!(
            normalize_cnpj("12.abc.345/01de-35").unwrap(),
            "12ABC34501DE35"
        );
        assert_eq!(
            normalize_cnpj(&"x".repeat(257)).unwrap_err().field,
            Some("beneficiaryCnpj")
        );
        assert_eq!(
            normalize_cnpj("112223330001AB").unwrap_err().field,
            Some("beneficiaryCnpj")
        );
    }

    #[test]
    fn checks_year_and_page_bounds() {
        assert_eq!(
            check_query(&ActionPlanQuery {
                year: Some(2019),
                ..ActionPlanQuery::default()
            })
            .unwrap_err()
            .field,
            Some("year")
        );
        assert_eq!(
            check_query(&ActionPlanQuery {
                beneficiary_cnpj: Some("123".to_owned()),
                ..ActionPlanQuery::default()
            })
            .unwrap_err()
            .field,
            Some("beneficiaryCnpj")
        );
        assert_eq!(
            check_query(&ActionPlanQuery {
                page: Some(0),
                ..ActionPlanQuery::default()
            })
            .unwrap_err()
            .field,
            Some("page")
        );
        assert!(
            check_query(&ActionPlanQuery {
                year: Some(2024),
                beneficiary_cnpj: Some("11222333000181".to_owned()),
                page: Some(2),
            })
            .is_ok()
        );
    }

    #[test]
    fn list_action_plans_refuses_bad_query_and_options() {
        let query = ActionPlanQuery {
            year: Some(2019),
            ..ActionPlanQuery::default()
        };
        assert_eq!(list_action_plans(&query).unwrap_err().field, Some("year"));
        let bad_opts = ClientOptions {
            base_url: Some("/relative".to_owned()),
            ..ClientOptions::default()
        };
        assert_eq!(
            list_action_plans_with(&ActionPlanQuery::default(), bad_opts)
                .unwrap_err()
                .field,
            Some("baseUrl")
        );
    }

    #[test]
    fn action_plan_rejects_bad_field_values() {
        let raw = |s: &str| RawValue::from_string(s.to_owned()).unwrap();
        let client = Client::new(FUNCTION, BASE_URL, ClientOptions::default()).unwrap();
        let good = || RawRow {
            id: raw("1"),
            code: "c".to_owned(),
            year: raw("2024"),
            modality: "Especial".to_owned(),
            status: "CIENTE".to_owned(),
            beneficiary_cnpj: "11222333000181".to_owned(),
            beneficiary_name: "N".to_owned(),
            beneficiary_uf: "MG".to_owned(),
            parliamentarian_name: "P".to_owned(),
            amendment_year: "2024".to_owned(),
            parliamentarian_code: "1".to_owned(),
            amendment_sequence: raw("1"),
            amendment_number: "1".to_owned(),
            amendment_formatted_code: "1".to_owned(),
            policy_areas: raw("null"),
            budget_description: raw("null"),
            impediment_reason: raw("null"),
            current_expense_amount: raw("0"),
            investment_amount: raw("0"),
            program_id: raw("1"),
        };
        for field in [
            "id",
            "year",
            "amendment_sequence",
            "policy_areas",
            "budget_description",
            "impediment_reason",
            "current_expense_amount",
            "investment_amount",
            "program_id",
        ] {
            let mut row = good();
            match field {
                "id" => row.id = raw("\"bad\""),
                "year" => row.year = raw("\"bad\""),
                "amendment_sequence" => row.amendment_sequence = raw("\"bad\""),
                "policy_areas" => row.policy_areas = raw("1"),
                "budget_description" => row.budget_description = raw("1"),
                "impediment_reason" => row.impediment_reason = raw("1"),
                "current_expense_amount" => row.current_expense_amount = raw("true"),
                "investment_amount" => row.investment_amount = raw("true"),
                _ => row.program_id = raw("\"bad\""),
            }
            assert!(
                action_plan(&client, row).is_err(),
                "expected err for {field}"
            );
        }
    }
}
