/// TCE-SP Transparência API: municipalities and monthly revenues (`tceSp.R1` to
/// `tceSp.R8`). Default host is `transparencia.tce.sp.gov.br`.
///
/// Municipal expenses are excluded (PESSOA FÍSICA PII and size; DEC-680).
/// Monetary `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`),
/// without numeric conversion (DEC-681).
library;

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// A São Paulo municipality audited by TCE-SP (`tceSp.R3`).
final class TceSpMunicipality {
  /// Creates a municipality record.
  const new({required this.slug, required this.name});

  /// URL slug used in revenue queries.
  final String slug;

  /// Display name.
  final String name;
}

/// Input record for [listRevenues] (`tceSp.R2`, DEC-682).
final class RevenueQuery {
  /// Creates a revenue query.
  const new({
    required this.municipality,
    required this.year,
    required this.month,
  });

  /// Municipality slug (trimmed, ASCII-lowercased,
  /// `^[a-z0-9]+(-[a-z0-9]+)*$`).
  final String municipality;

  /// Fiscal year (`2014..2100`).
  final int year;

  /// Calendar month (`1..12`).
  final int month;
}

/// One monthly municipal revenue row from TCE-SP (`tceSp.R4`).
///
/// [amount] stays verbatim in Brazilian format (e.g. `"3.792,38"`), without
/// numeric conversion (DEC-681).
final class Revenue {
  /// Creates a revenue row.
  const new({
    required this.agency,
    required this.month,
    required this.source,
    required this.application,
    required this.heading,
    required this.subheading,
    required this.amount,
  });

  /// Municipal agency (`orgao`).
  final String agency;

  /// Month label in Portuguese (`mes`).
  final String month;

  /// Resource source (`ds_fonte_recurso`).
  final String source;

  /// Fixed application code and description (`ds_cd_aplicacao_fixo`).
  final String application;

  /// Revenue heading (`ds_alinea`), preserved verbatim.
  final String heading;

  /// Revenue subheading (`ds_subalinea`), often `""`.
  final String subheading;

  /// Collected amount verbatim in Brazilian format (`vl_arrecadacao`).
  final String amount;
}

const String _baseUrl = 'https://transparencia.tce.sp.gov.br';
const String _ruleQuery = 'tceSp.R2';
const int _maxCodePoints = 256;
const int _yearMin = 2014;
const int _yearMax = 2100;
const int _monthMin = 1;
const int _monthMax = 12;
final RegExp _slugPattern = RegExp(r'^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$');

/// Lists São Paulo municipalities audited by TCE-SP, sorted ascending by
/// `slug` (`tceSp.R3`).
Future<List<TceSpMunicipality>> listMunicipalities({
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'tceSp.listMunicipalities';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final body = await getJson(client, '/api/json/municipios');
  return listOf(fn, body, _municipalityOf)
    ..sort((a, b) => a.slug.compareTo(b.slug));
}

/// Lists monthly revenues for a TCE-SP municipality in server order
/// (`tceSp.R4`).
///
/// `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without
/// numeric conversion (DEC-681).
Future<List<Revenue>> listRevenues(
  RevenueQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'tceSp.listRevenues';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final slug = _validateMunicipality(fn, query.municipality);
  final year = _validateRange(fn, query.year, 'year', _yearMin, _yearMax);
  final month = _validateRange(fn, query.month, 'month', _monthMin, _monthMax);
  final body = await getJson(client, '/api/json/receitas/$slug/$year/$month');
  return listOf(fn, body, _revenueOf);
}

String _validateMunicipality(String fn, String raw) {
  if (raw.length > _maxCodePoints && raw.runes.length > _maxCodePoints) {
    throw badArgument(
      fn,
      'municipality',
      _ruleQuery,
      'municipality exceeds 256 code points',
    );
  }
  final slug = trim(raw);
  if (!_slugPattern.hasMatch(slug)) {
    throw badArgument(
      fn,
      'municipality',
      _ruleQuery,
      r'municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$',
    );
  }
  return slug.toLowerCase();
}

int _validateRange(String fn, int value, String field, int lo, int hi) {
  if (value < lo || value > hi) {
    throw badArgument(
      fn,
      field,
      _ruleQuery,
      '$field must be between $lo and $hi',
    );
  }
  return value;
}

TceSpMunicipality _municipalityOf(Item raw) => TceSpMunicipality(
  slug: raw.text('municipio'),
  name: raw.text('municipio_extenso'),
);

Revenue _revenueOf(Item raw) => Revenue(
  agency: raw.text('orgao'),
  month: raw.text('mes'),
  source: raw.text('ds_fonte_recurso'),
  application: raw.text('ds_cd_aplicacao_fixo'),
  heading: raw.text('ds_alinea'),
  subheading: raw.text('ds_subalinea'),
  amount: raw.text('vl_arrecadacao'),
);
