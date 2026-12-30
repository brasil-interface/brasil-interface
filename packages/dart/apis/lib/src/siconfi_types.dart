/// Public types and enums for the SICONFI client.
library;

/// Statement type for RREO and RGF queries (DEC-523).
enum StatementType {
  /// Standard statement (`RREO` or `RGF`).
  standard,

  /// Simplified statement (`RREO Simplificado` or `RGF Simplificado`).
  simplified,
}

/// Periodicity for RGF queries (DEC-523).
enum Periodicity {
  /// Every four months (`Q`).
  quadrimestral,

  /// Every six months (`S`).
  semestral,
}

/// One federative entity from `/entes` (siconfi.R3).
final class SiconfiEntity {
  /// Creates an entity row.
  const new({
    required this.ibgeCode,
    required this.name,
    required this.isCapital,
    required this.region,
    required this.uf,
    required this.sphere,
    required this.year,
    required this.population,
    required this.cnpj,
  });

  /// IBGE entity code.
  final int ibgeCode;

  /// Entity name.
  final String name;

  /// Whether the municipality is a state capital.
  final bool isCapital;

  /// Geographic region code.
  final String region;

  /// State abbreviation, or null for União.
  final String? uf;

  /// Government sphere.
  final String sphere;

  /// Reference year for population data.
  final int year;

  /// Estimated population.
  final int population;

  /// Main CNPJ (14 digits).
  final String cnpj;
}

/// One row from `/rreo` (siconfi.R4).
final class RreoEntry {
  /// Creates an RREO row.
  const new({
    required this.year,
    required this.statementType,
    required this.period,
    required this.periodicity,
    required this.institution,
    required this.ibgeCode,
    required this.uf,
    required this.population,
    required this.annex,
    required this.sphere,
    required this.label,
    required this.column,
    required this.accountCode,
    required this.account,
    required this.value,
  });

  /// Fiscal year.
  final int year;

  /// Statement type.
  final String statementType;

  /// Bimonth period (1 to 6).
  final int period;

  /// Periodicity (`B`).
  final String periodicity;

  /// Reporting institution name.
  final String institution;

  /// IBGE entity code.
  final int ibgeCode;

  /// State abbreviation.
  final String uf;

  /// Estimated population.
  final int population;

  /// Report annex name.
  final String annex;

  /// Government sphere.
  final String sphere;

  /// Table label.
  final String label;

  /// Column label.
  final String column;

  /// Account code.
  final String accountCode;

  /// Account description.
  final String account;

  /// Signed decimal value text.
  final String value;
}

/// One row from `/rgf` (siconfi.R5).
final class RgfEntry {
  /// Creates an RGF row.
  const new({
    required this.year,
    required this.period,
    required this.periodicity,
    required this.institution,
    required this.ibgeCode,
    required this.uf,
    required this.power,
    required this.population,
    required this.annex,
    required this.sphere,
    required this.label,
    required this.column,
    required this.accountCode,
    required this.account,
    required this.value,
  });

  /// Fiscal year.
  final int year;

  /// Period (1 to 3 for quadrimestral, 1 to 2 for semestral).
  final int period;

  /// Periodicity (`Q` or `S`).
  final String periodicity;

  /// Reporting institution name.
  final String institution;

  /// IBGE entity code.
  final int ibgeCode;

  /// State abbreviation.
  final String uf;

  /// Power code (`E`, `L`, `J`, `M` or `D`).
  final String power;

  /// Estimated population.
  final int population;

  /// Report annex name.
  final String annex;

  /// Government sphere.
  final String sphere;

  /// Table label.
  final String label;

  /// Column label.
  final String column;

  /// Account code.
  final String accountCode;

  /// Account description.
  final String account;

  /// Signed decimal value text.
  final String value;
}

/// One row from `/dca` (siconfi.R6).
final class DcaEntry {
  /// Creates a DCA row.
  const new({
    required this.year,
    required this.institution,
    required this.ibgeCode,
    required this.uf,
    required this.annex,
    required this.label,
    required this.column,
    required this.accountCode,
    required this.account,
    required this.value,
    required this.population,
  });

  /// Fiscal year.
  final int year;

  /// Reporting institution name.
  final String institution;

  /// IBGE entity code.
  final int ibgeCode;

  /// State abbreviation.
  final String uf;

  /// Report annex name.
  final String annex;

  /// Table label.
  final String label;

  /// Column label.
  final String column;

  /// Account code.
  final String accountCode;

  /// Account description.
  final String account;

  /// Signed decimal value text.
  final String value;

  /// Estimated population.
  final int population;
}
