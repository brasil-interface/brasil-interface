namespace BrasilInterface.Apis;

/// <summary>Statement type for SICONFI RREO and RGF reports (DEC-523).</summary>
public enum StatementType
{
    /// <summary>Standard statement (RREO or RGF).</summary>
    Standard,

    /// <summary>Simplified statement (RREO Simplificado or RGF Simplificado).</summary>
    Simplified,
}

/// <summary>Periodicity for SICONFI RGF reports (DEC-523).</summary>
public enum Periodicity
{
    /// <summary>Every four months (Q).</summary>
    Quadrimestral,

    /// <summary>Every six months (S).</summary>
    Semestral,
}

/// <summary>Input record for SICONFI <c>/rreo</c> (siconfi.R4, siconfi.R7).</summary>
/// <param name="Year">Fiscal year (1 to 9999).</param>
/// <param name="Period">Bimonth period (1 to 6).</param>
/// <param name="EntityCode">IBGE entity code (1 to 9999999).</param>
/// <param name="StatementType">Optional statement type (defaults to Standard).</param>
/// <param name="Annex">Optional annex filter (<c>no_anexo</c>).</param>
public sealed record RreoQuery(
    long Year,
    long Period,
    long EntityCode,
    StatementType? StatementType = null,
    string? Annex = null);

/// <summary>Input record for SICONFI <c>/rgf</c> (siconfi.R5, siconfi.R7).</summary>
/// <param name="Year">Fiscal year (1 to 9999).</param>
/// <param name="Period">Period (1 to 3 for quadrimestral, 1 to 2 for semestral).</param>
/// <param name="EntityCode">IBGE entity code (1 to 9999999).</param>
/// <param name="Power">Power code (E, L, J, M or D).</param>
/// <param name="Periodicity">Optional periodicity (defaults to Quadrimestral).</param>
/// <param name="StatementType">Optional statement type (defaults to Standard).</param>
/// <param name="Annex">Optional annex filter (<c>no_anexo</c>).</param>
public sealed record RgfQuery(
    long Year,
    long Period,
    long EntityCode,
    string? Power,
    Periodicity? Periodicity = null,
    StatementType? StatementType = null,
    string? Annex = null);

/// <summary>Input record for SICONFI <c>/dca</c> (siconfi.R6, siconfi.R7).</summary>
/// <param name="Year">Fiscal year (1 to 9999).</param>
/// <param name="EntityCode">IBGE entity code (1 to 9999999).</param>
/// <param name="Annex">Optional annex filter (<c>no_anexo</c>).</param>
public sealed record DcaQuery(
    long Year,
    long EntityCode,
    string? Annex = null);

/// <summary>One federative entity from SICONFI <c>/entes</c> (siconfi.R3).</summary>
/// <param name="IbgeCode">IBGE entity code.</param>
/// <param name="Name">Entity name.</param>
/// <param name="IsCapital">Whether the municipality is a state capital.</param>
/// <param name="Region">Geographic region code.</param>
/// <param name="Uf">State abbreviation, or null for União.</param>
/// <param name="Sphere">Government sphere.</param>
/// <param name="Year">Population reference year.</param>
/// <param name="Population">Estimated population.</param>
/// <param name="Cnpj">Main CNPJ (14 digits).</param>
public sealed record SiconfiEntity(
    long IbgeCode,
    string Name,
    bool IsCapital,
    string Region,
    string? Uf,
    string Sphere,
    long Year,
    long Population,
    string Cnpj);

/// <summary>One row from SICONFI <c>/rreo</c> (siconfi.R4).</summary>
/// <param name="Year">Fiscal year.</param>
/// <param name="StatementType">Statement type.</param>
/// <param name="Period">Bimonth period (1 to 6).</param>
/// <param name="Periodicity">Periodicity (B).</param>
/// <param name="Institution">Reporting institution name.</param>
/// <param name="IbgeCode">IBGE entity code.</param>
/// <param name="Uf">State abbreviation.</param>
/// <param name="Population">Estimated population.</param>
/// <param name="Annex">Report annex name.</param>
/// <param name="Sphere">Government sphere.</param>
/// <param name="Label">Table label.</param>
/// <param name="Column">Column label.</param>
/// <param name="AccountCode">Account code.</param>
/// <param name="Account">Account description.</param>
/// <param name="Value">Signed decimal value text.</param>
public sealed record RreoEntry(
    long Year,
    string StatementType,
    long Period,
    string Periodicity,
    string Institution,
    long IbgeCode,
    string Uf,
    long Population,
    string Annex,
    string Sphere,
    string Label,
    string Column,
    string AccountCode,
    string Account,
    string Value);

/// <summary>One row from SICONFI <c>/rgf</c> (siconfi.R5).</summary>
/// <param name="Year">Fiscal year.</param>
/// <param name="Period">Period (1 to 3 for quadrimestral, 1 to 2 for semestral).</param>
/// <param name="Periodicity">Periodicity (Q or S).</param>
/// <param name="Institution">Reporting institution name.</param>
/// <param name="IbgeCode">IBGE entity code.</param>
/// <param name="Uf">State abbreviation.</param>
/// <param name="Power">Power code (E, L, J, M or D).</param>
/// <param name="Population">Estimated population.</param>
/// <param name="Annex">Report annex name.</param>
/// <param name="Sphere">Government sphere.</param>
/// <param name="Label">Table label.</param>
/// <param name="Column">Column label.</param>
/// <param name="AccountCode">Account code.</param>
/// <param name="Account">Account description.</param>
/// <param name="Value">Signed decimal value text.</param>
public sealed record RgfEntry(
    long Year,
    long Period,
    string Periodicity,
    string Institution,
    long IbgeCode,
    string Uf,
    string Power,
    long Population,
    string Annex,
    string Sphere,
    string Label,
    string Column,
    string AccountCode,
    string Account,
    string Value);

/// <summary>One row from SICONFI <c>/dca</c> (siconfi.R6).</summary>
/// <param name="Year">Fiscal year.</param>
/// <param name="Institution">Reporting institution name.</param>
/// <param name="IbgeCode">IBGE entity code.</param>
/// <param name="Uf">State abbreviation.</param>
/// <param name="Annex">Report annex name.</param>
/// <param name="Label">Table label.</param>
/// <param name="Column">Column label.</param>
/// <param name="AccountCode">Account code.</param>
/// <param name="Account">Account description.</param>
/// <param name="Value">Signed decimal value text.</param>
/// <param name="Population">Estimated population.</param>
public sealed record DcaEntry(
    long Year,
    string Institution,
    long IbgeCode,
    string Uf,
    string Annex,
    string Label,
    string Column,
    string AccountCode,
    string Account,
    string Value,
    long Population);
