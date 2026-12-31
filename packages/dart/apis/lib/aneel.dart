/// ANEEL Dados Abertos CKAN v3 client (aneel.R1 to R9). Network: the default
/// host is `dadosabertos.aneel.gov.br`.
///
/// Import with a prefix:
/// `import 'package:brasil_interface_apis/aneel.dart' as aneel;`
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/iso_date.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// One activated electricity tariff flag record (aneel.R3).
final class TariffFlag {
  /// Creates a tariff flag record.
  const new({
    required this.id,
    required this.generatedDate,
    required this.competenceDate,
    required this.flagName,
    required this.additionalValue,
  });

  /// Record id (`_id`).
  final int id;

  /// Dataset generation ISO date (`DatGeracaoConjuntoDados`).
  final String generatedDate;

  /// Competence ISO date (`DatCompetencia`).
  final String competenceDate;

  /// Activated flag name (`NomBandeiraAcionada`).
  final String flagName;

  /// Raw additional value text verbatim (`VlrAdicionalBandeira`).
  final String additionalValue;

  @override
  String toString() =>
      'TariffFlag(id: $id, competenceDate: $competenceDate, '
      'flagName: $flagName)';
}

/// One page of tariff flags (aneel.R3).
final class TariffFlagPage {
  /// Creates a page of tariff flags.
  const new({required this.items, required this.hasMore});

  /// Records returned on this page.
  final List<TariffFlag> items;

  /// True when more records exist after this page.
  final bool hasMore;
}

/// Search query record for [searchDatasets] (aneel.R4).
final class AneelDatasetSearchQuery {
  /// Creates a dataset search query.
  const new({required this.query, this.page});

  /// Search text (trimmed, 1..256 code points before trim).
  final String query;

  /// Optional 1-based page number (null defaults to 1).
  final int? page;
}

/// One public ANEEL dataset summary (aneel.R6).
final class AneelDatasetSummary {
  /// Creates a dataset summary.
  const new({
    required this.id,
    required this.name,
    required this.title,
    required this.notes,
    required this.organization,
    required this.resourceCount,
    required this.modifiedAt,
    required this.licenseTitle,
  });

  /// Dataset UUID.
  final String id;

  /// Dataset slug.
  final String name;

  /// Dataset title.
  final String title;

  /// Optional description.
  final String? notes;

  /// Optional organization title.
  final String? organization;

  /// Number of resources.
  final int resourceCount;

  /// Optional last-modified timestamp.
  final String? modifiedAt;

  /// Optional license title.
  final String? licenseTitle;
}

/// One page of dataset summaries (aneel.R6).
final class AneelDatasetPage {
  /// Creates a page of dataset summaries.
  const new({required this.items, required this.hasMore});

  /// Summaries returned on this page.
  final List<AneelDatasetSummary> items;

  /// True when more datasets exist after this page.
  final bool hasMore;
}

const String _flagsFn = 'aneel.listTariffFlags';
const String _datasetsFn = 'aneel.searchDatasets';
const String _baseUrl = 'https://dadosabertos.aneel.gov.br';
const String _resourceId = '0591b8f6-fe54-437b-b72b-1aa2efd46e42';
const int _flagPageSize = 50;
const int _datasetPageSize = 20;
const int _maxPage = 1000000;
const String _unreserved =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

void _checkPage(String fn, int page) {
  if (page < 1 || page > _maxPage) {
    throw badArgument(
      fn,
      'page',
      'aneel.R1',
      'page must be an integer from 1 to 1000000',
    );
  }
}

String _queryTextOf(String value) {
  final text = trim(underCap(_datasetsFn, 'query', value, rule: 'aneel.R4'));
  if (text.isEmpty) {
    throw badArgument(_datasetsFn, 'query', 'aneel.R4', 'query is empty');
  }
  return text;
}

String _encodeValue(String text) {
  final out = StringBuffer();
  for (final b in utf8.encode(text)) {
    final c = String.fromCharCode(b);
    if (b < 0x80 && _unreserved.contains(c)) {
      out.write(c);
    } else {
      out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

Item _envelopeOf(String fn, Object? body, String numberKey) {
  if (body is! Map<String, Object?>) throw mismatch(fn);
  if (body['success'] != true) throw mismatch(fn);
  final result = body['result'];
  if (result is! Map<String, Object?>) throw mismatch(fn);
  return Item(fn, result, numberKey);
}

String _isoDate(String fn, Item item, String key) {
  final text = item.text(key);
  if (parseDay(text) == null) throw mismatch(fn);
  return text;
}

TariffFlag _flagOf(Object? raw, String numberKey) {
  final row = Item(_flagsFn, raw, numberKey);
  return TariffFlag(
    id: row.whole('_id'),
    generatedDate: _isoDate(_flagsFn, row, 'DatGeracaoConjuntoDados'),
    competenceDate: _isoDate(_flagsFn, row, 'DatCompetencia'),
    flagName: row.text('NomBandeiraAcionada'),
    additionalValue: row.text('VlrAdicionalBandeira'),
  );
}

AneelDatasetSummary _datasetOf(Object? raw, String numberKey) {
  final row = Item(_datasetsFn, raw, numberKey);
  final map = raw! as Map<String, Object?>;
  if (!map.containsKey('organization')) throw mismatch(_datasetsFn);
  final org = map['organization'];
  final orgTitle = switch (org) {
    null => null,
    final Map<String, Object?> m => Item(
      _datasetsFn,
      m,
      numberKey,
    ).textOrNull('title'),
    _ => throw mismatch(_datasetsFn),
  };
  return AneelDatasetSummary(
    id: row.text('id'),
    name: row.text('name'),
    title: row.text('title'),
    notes: row.textOrNull('notes'),
    organization: orgTitle,
    resourceCount: row.whole('num_resources'),
    modifiedAt: row.textOrNull('metadata_modified'),
    licenseTitle: row.textOrNull('license_title'),
  );
}

/// Lists one page of ANEEL activated electricity tariff flags (50 per page).
Future<TariffFlagPage> listTariffFlags(
  int page, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  final client = clientOf(
    _flagsFn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  _checkPage(_flagsFn, page);
  final offset = (page - 1) * _flagPageSize;
  final path =
      '/api/3/action/datastore_search?resource_id=$_resourceId'
      '&limit=$_flagPageSize&offset=$offset';
  final body = await getJson(
    client,
    path,
    keepNumbers: true,
    notFoundRule: 'aneel.R7',
  );
  final result = _envelopeOf(_flagsFn, body, client.numberKey);
  final total = result.whole('total');
  final items = [
    for (final raw in result.array('records')) _flagOf(raw, client.numberKey),
  ];
  return TariffFlagPage(items: items, hasMore: offset + items.length < total);
}

/// Searches public ANEEL datasets by text (20 results per page).
Future<AneelDatasetPage> searchDatasets(
  AneelDatasetSearchQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  final client = clientOf(
    _datasetsFn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final text = _queryTextOf(query.query);
  final page = query.page ?? 1;
  _checkPage(_datasetsFn, page);
  final start = (page - 1) * _datasetPageSize;
  final path =
      '/api/3/action/package_search?q=${_encodeValue(text)}'
      '&rows=$_datasetPageSize&start=$start';
  final body = await getJson(
    client,
    path,
    keepNumbers: true,
    notFoundRule: 'aneel.R7',
  );
  final result = _envelopeOf(_datasetsFn, body, client.numberKey);
  final count = result.whole('count');
  final items = [
    for (final raw in result.array('results'))
      _datasetOf(raw, client.numberKey),
  ];
  return AneelDatasetPage(items: items, hasMore: start + items.length < count);
}
