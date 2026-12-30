//! Public types and options for the SICONFI client.

use serde::Deserialize;
use serde_json::value::RawValue;

#[derive(Deserialize)]
pub(super) struct Page {
    pub(super) items: Vec<Box<RawValue>>,
    #[serde(rename = "hasMore")]
    pub(super) has_more: bool,
}

#[derive(Deserialize)]
pub(super) struct RawEntity {
    pub(super) cod_ibge: Box<RawValue>,
    pub(super) ente: String,
    pub(super) capital: String,
    pub(super) regiao: String,
    pub(super) uf: Box<RawValue>,
    pub(super) esfera: String,
    pub(super) exercicio: Box<RawValue>,
    pub(super) populacao: Box<RawValue>,
    pub(super) cnpj: String,
}

#[derive(Deserialize)]
pub(super) struct RawRreo {
    pub(super) exercicio: Box<RawValue>,
    pub(super) demonstrativo: String,
    pub(super) periodo: Box<RawValue>,
    pub(super) periodicidade: String,
    pub(super) instituicao: String,
    pub(super) cod_ibge: Box<RawValue>,
    pub(super) uf: String,
    pub(super) populacao: Box<RawValue>,
    pub(super) anexo: String,
    pub(super) esfera: String,
    pub(super) rotulo: String,
    pub(super) coluna: String,
    pub(super) cod_conta: String,
    pub(super) conta: String,
    pub(super) valor: Box<RawValue>,
}

#[derive(Deserialize)]
pub(super) struct RawRgf {
    pub(super) exercicio: Box<RawValue>,
    pub(super) periodo: Box<RawValue>,
    pub(super) periodicidade: String,
    pub(super) instituicao: String,
    pub(super) cod_ibge: Box<RawValue>,
    pub(super) uf: String,
    pub(super) co_poder: String,
    pub(super) populacao: Box<RawValue>,
    pub(super) anexo: String,
    pub(super) esfera: String,
    pub(super) rotulo: String,
    pub(super) coluna: String,
    pub(super) cod_conta: String,
    pub(super) conta: String,
    pub(super) valor: Box<RawValue>,
}

#[derive(Deserialize)]
pub(super) struct RawDca {
    pub(super) exercicio: Box<RawValue>,
    pub(super) instituicao: String,
    pub(super) cod_ibge: Box<RawValue>,
    pub(super) uf: String,
    pub(super) anexo: String,
    pub(super) rotulo: String,
    pub(super) coluna: String,
    pub(super) cod_conta: String,
    pub(super) conta: String,
    pub(super) valor: Box<RawValue>,
    pub(super) populacao: Box<RawValue>,
}

/// Statement type for RREO and RGF queries (DEC-523).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum StatementType {
    /// Standard statement (`RREO` or `RGF`).
    #[default]
    Standard,
    /// Simplified statement (`RREO Simplificado` or `RGF Simplificado`).
    Simplified,
}

/// Periodicity for RGF queries (DEC-523).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Periodicity {
    /// Every four months (`Q`).
    #[default]
    Quadrimestral,
    /// Every six months (`S`).
    Semestral,
}

/// Input record for [`super::get_rreo`] and [`super::get_rreo_with`] (`siconfi.R4`, `siconfi.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RreoQuery {
    /// Fiscal year (1..9999).
    pub year: i64,
    /// Bimonth period (1..6).
    pub period: i64,
    /// IBGE entity code (1..9999999).
    pub entity_code: i64,
    /// Statement type (`None` defaults to `Standard`).
    pub statement_type: Option<StatementType>,
    /// Optional annex filter (`no_anexo`).
    pub annex: Option<String>,
}

/// Input record for [`super::get_rgf`] and [`super::get_rgf_with`] (`siconfi.R5`, `siconfi.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RgfQuery {
    /// Fiscal year (1..9999).
    pub year: i64,
    /// Period (1..3 for quadrimestral, 1..2 for semestral).
    pub period: i64,
    /// IBGE entity code (1..9999999).
    pub entity_code: i64,
    /// Power code (`E`, `L`, `J`, `M`, `D`).
    pub power: String,
    /// Reporting periodicity (`None` defaults to `Quadrimestral`).
    pub periodicity: Option<Periodicity>,
    /// Statement type (`None` defaults to `Standard`).
    pub statement_type: Option<StatementType>,
    /// Optional annex filter (`no_anexo`).
    pub annex: Option<String>,
}

/// Input record for [`super::get_dca`] and [`super::get_dca_with`] (`siconfi.R6`, `siconfi.R7`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DcaQuery {
    /// Fiscal year (1..9999).
    pub year: i64,
    /// IBGE entity code (1..9999999).
    pub entity_code: i64,
    /// Optional annex filter (`no_anexo`).
    pub annex: Option<String>,
}

/// One federative entity from `/entes` (`siconfi.R3`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SiconfiEntity {
    /// IBGE entity code.
    pub ibge_code: i64,
    /// Entity name.
    pub name: String,
    /// Whether the municipality is a state capital.
    pub is_capital: bool,
    /// Geographic region code.
    pub region: String,
    /// State abbreviation, or `None` for União.
    pub uf: Option<String>,
    /// Government sphere (`U`, `E`, `D`, `M`).
    pub sphere: String,
    /// Reference year for population data.
    pub year: i64,
    /// Estimated population.
    pub population: i64,
    /// Main CNPJ (14 digits).
    pub cnpj: String,
}

/// One row from `/rreo` (`siconfi.R4`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RreoEntry {
    /// Fiscal year.
    pub year: i64,
    /// Statement type (`RREO` or `RREO Simplificado`).
    pub statement_type: String,
    /// Bimonth period (1..6).
    pub period: i64,
    /// Periodicity (`B`).
    pub periodicity: String,
    /// Reporting institution name.
    pub institution: String,
    /// IBGE entity code.
    pub ibge_code: i64,
    /// State abbreviation (or `BR` for União).
    pub uf: String,
    /// Estimated population.
    pub population: i64,
    /// Report annex name.
    pub annex: String,
    /// Government sphere.
    pub sphere: String,
    /// Table label within the annex.
    pub label: String,
    /// Column label.
    pub column: String,
    /// Account code.
    pub account_code: String,
    /// Account description.
    pub account: String,
    /// Signed decimal monetary value as text.
    pub value: String,
}

/// One row from `/rgf` (`siconfi.R5`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RgfEntry {
    /// Fiscal year.
    pub year: i64,
    /// Period (1..3 for quadrimestral, 1..2 for semestral).
    pub period: i64,
    /// Periodicity (`Q` or `S`).
    pub periodicity: String,
    /// Reporting institution name.
    pub institution: String,
    /// IBGE entity code.
    pub ibge_code: i64,
    /// State abbreviation (or `BR` for União).
    pub uf: String,
    /// Power code (`E`, `L`, `J`, `M`, `D`).
    pub power: String,
    /// Estimated population.
    pub population: i64,
    /// Report annex name.
    pub annex: String,
    /// Government sphere.
    pub sphere: String,
    /// Table label within the annex.
    pub label: String,
    /// Column label.
    pub column: String,
    /// Account code.
    pub account_code: String,
    /// Account description.
    pub account: String,
    /// Signed decimal monetary value as text.
    pub value: String,
}

/// One row from `/dca` (`siconfi.R6`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DcaEntry {
    /// Fiscal year.
    pub year: i64,
    /// Reporting institution name.
    pub institution: String,
    /// IBGE entity code.
    pub ibge_code: i64,
    /// State abbreviation (or `BR` for União).
    pub uf: String,
    /// Report annex name.
    pub annex: String,
    /// Table label within the annex.
    pub label: String,
    /// Column label.
    pub column: String,
    /// Account code.
    pub account_code: String,
    /// Account description.
    pub account: String,
    /// Signed decimal monetary value as text.
    pub value: String,
    /// Estimated population.
    pub population: i64,
}
