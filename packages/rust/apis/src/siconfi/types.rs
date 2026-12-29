//! Public types and options for the SICONFI client.

use std::time::Duration;

use crate::ClientOptions;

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

/// Options for [`get_rreo_with`].
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetRreoOptions {
    /// Statement type (`Standard` or `Simplified`).
    pub statement_type: StatementType,
    /// Optional annex filter (`no_anexo`).
    pub annex: Option<String>,
    /// Override base URL.
    pub base_url: Option<String>,
    /// Per-request timeout.
    pub timeout: Option<Duration>,
    /// Custom `User-Agent` header.
    pub user_agent: Option<String>,
}

impl From<ClientOptions> for GetRreoOptions {
    fn from(o: ClientOptions) -> Self {
        Self {
            statement_type: StatementType::Standard,
            annex: None,
            base_url: o.base_url,
            timeout: o.timeout,
            user_agent: o.user_agent,
        }
    }
}

/// Options for [`get_rgf_with`].
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetRgfOptions {
    /// Reporting periodicity (`Quadrimestral` or `Semestral`).
    pub periodicity: Periodicity,
    /// Statement type (`Standard` or `Simplified`).
    pub statement_type: StatementType,
    /// Optional annex filter (`no_anexo`).
    pub annex: Option<String>,
    /// Override base URL.
    pub base_url: Option<String>,
    /// Per-request timeout.
    pub timeout: Option<Duration>,
    /// Custom `User-Agent` header.
    pub user_agent: Option<String>,
}

impl From<ClientOptions> for GetRgfOptions {
    fn from(o: ClientOptions) -> Self {
        Self {
            periodicity: Periodicity::Quadrimestral,
            statement_type: StatementType::Standard,
            annex: None,
            base_url: o.base_url,
            timeout: o.timeout,
            user_agent: o.user_agent,
        }
    }
}

/// Options for [`get_dca_with`].
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct GetDcaOptions {
    /// Optional annex filter (`no_anexo`).
    pub annex: Option<String>,
    /// Override base URL.
    pub base_url: Option<String>,
    /// Per-request timeout.
    pub timeout: Option<Duration>,
    /// Custom `User-Agent` header.
    pub user_agent: Option<String>,
}

impl From<ClientOptions> for GetDcaOptions {
    fn from(o: ClientOptions) -> Self {
        Self {
            annex: None,
            base_url: o.base_url,
            timeout: o.timeout,
            user_agent: o.user_agent,
        }
    }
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

