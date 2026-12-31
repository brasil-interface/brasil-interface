/// BNDES Dados Abertos CKAN v3 catalog client (`bndes.R1` to `R8`).
///
/// Import with a prefix:
/// `import 'package:brasil_interface_apis/bndes.dart' as bndes;`
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Search parameters for BNDES CKAN datasets (`bndes.R1`).
final class BndesDatasetSearchQuery {
  /// Creates search parameters.
  const new({required this.query, this.page});

  /// Search text (non-empty after trim, at most 256 code points before trim).
  final String query;

  /// Optional 1-based page number; defaults to 1.
  final int? page;
}

/// One dataset summary returned by [searchDatasets] (`bndes.R4`).
final class BndesDatasetSummary {
  /// Creates a summary.
  const new({
    required this.id,
    required this.name,
    required this.title,
    required this.notes,
    required this.link,
    required this.organization,
    required this.modifiedAt,
    required this.resourceCount,
  });

  /// Dataset UUID.
  final String id;

  /// Dataset slug name.
  final String name;

  /// Display title.
  final String title;

  /// Optional notes.
  final String? notes;

  /// Optional dataset page link.
  final String? link;

  /// Optional organization title.
  final String? organization;

  /// Optional modified timestamp string.
  final String? modifiedAt;

  /// Number of attached resources.
  final int resourceCount;
}

/// One page of dataset search results (`bndes.R4`).
final class BndesDatasetPage {
  /// Creates a page.
  const new({required this.items, required this.hasMore});

  /// Datasets on this page.
  final List<BndesDatasetSummary> items;

  /// Whether more results follow this page.
  final bool hasMore;
}

/// One resource attached to a [BndesDataset] (`bndes.R5`).
final class BndesDatasetResource {
  /// Creates a resource.
  const new({
    required this.id,
    required this.name,
    required this.format,
    required this.resourceLink,
    required this.description,
    required this.size,
    required this.lastModified,
  });

  /// Resource id.
  final String id;

  /// Resource name.
  final String name;

  /// Resource format.
  final String format;

  /// Optional resource link.
  final String? resourceLink;

  /// Optional description.
  final String? description;

  /// Optional size in bytes.
  final int? size;

  /// Optional last-modified timestamp string.
  final String? lastModified;
}

/// Full dataset metadata returned by [getDataset] (`bndes.R5`).
final class BndesDataset {
  /// Creates a dataset.
  const new({
    required this.id,
    required this.name,
    required this.title,
    required this.notes,
    required this.link,
    required this.organization,
    required this.licenseTitle,
    required this.modifiedAt,
    required this.tags,
    required this.resources,
  });

  /// Dataset UUID.
  final String id;

  /// Dataset slug name.
  final String name;

  /// Display title.
  final String title;

  /// Optional notes.
  final String? notes;

  /// Optional dataset page link.
  final String? link;

  /// Optional organization title.
  final String? organization;

  /// Optional license title.
  final String? licenseTitle;

  /// Optional modified timestamp string.
  final String? modifiedAt;

  /// Tag names.
  final List<String> tags;

  /// Attached resources.
  final List<BndesDatasetResource> resources;
}

const String _baseUrl = 'https://dadosabertos.bndes.gov.br';
const int _pageSize = 20;
const int _maxPage = 450359962737049;
const String _unreserved =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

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

String _cleanText(
  String fn,
  String field,
  String rule,
  String value, {
  required bool asInput,
}) {
  if (value.runes.length > 256) {
    throw badArgument(fn, field, rule, '$field is over 256 code points');
  }
  if (!wellFormed(value)) {
    throw asInput
        ? badInput(fn, field, rule, '$field is not valid text')
        : badArgument(fn, field, rule, '$field is not valid text');
  }
  final text = trim(value);
  if (text.isEmpty) {
    throw badArgument(fn, field, rule, '$field is empty');
  }
  return text;
}

Item _envelopeResult(String fn, Object? body, String numberKey) {
  if (body is! Map<String, Object?> ||
      body['success'] != true ||
      body['result'] is! Map<String, Object?>) {
    throw mismatch(fn);
  }
  return Item(fn, body['result'], numberKey);
}

String? _optLink(Item item, String key) {
  final link = item.textOrNull(key);
  return link == '' ? null : link;
}

String? _orgTitle(String fn, Item item, String numberKey) =>
    item.optItem('organization')?.text('title');

BndesDatasetSummary _summaryOf(String fn, Object? raw, String numberKey) {
  final item = Item(fn, raw, numberKey);
  return BndesDatasetSummary(
    id: item.text('id'),
    name: item.text('name'),
    title: item.text('title'),
    notes: item.textOrNull('notes'),
    link: _optLink(item, 'url'),
    organization: _orgTitle(fn, item, numberKey),
    modifiedAt: item.textOrNull('metadata_modified'),
    resourceCount: item.whole('num_resources'),
  );
}

BndesDatasetResource _resourceOf(String fn, Object? raw, String numberKey) {
  final item = Item(fn, raw, numberKey);
  return BndesDatasetResource(
    id: item.text('id'),
    name: item.text('name'),
    format: item.text('format'),
    resourceLink: _optLink(item, 'url'),
    description: item.textOrNull('description'),
    size: item.wholeOrNull('size'),
    lastModified: item.textOrNull('last_modified'),
  );
}

/// Search public datasets in the BNDES CKAN v3 catalog (20 per page).
Future<BndesDatasetPage> searchDatasets(
  BndesDatasetSearchQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'bndes.searchDatasets';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final text = _cleanText(fn, 'query', 'bndes.R1', query.query, asInput: false);
  final page = query.page ?? 1;
  if (page < 1 || page > _maxPage) {
    throw badArgument(fn, 'page', 'bndes.R1', 'page is out of range');
  }
  final start = (page - 1) * _pageSize;
  final path =
      '/api/3/action/package_search?q=${_encodeValue(text)}'
      '&rows=$_pageSize&start=$start';
  final body = await getJson(client, path, keepNumbers: true);
  final result = _envelopeResult(fn, body, client.numberKey);
  final count = result.whole('count');
  final items = [
    for (final raw in result.array('results'))
      _summaryOf(fn, raw, client.numberKey),
  ];
  return BndesDatasetPage(items: items, hasMore: start + items.length < count);
}

/// Fetch metadata and resources for a BNDES dataset by slug or UUID
/// (`null` on HTTP 404).
Future<BndesDataset?> getDataset(
  String name, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'bndes.getDataset';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final text = _cleanText(fn, 'name', 'bndes.R2', name, asInput: true);
  final reply = await get(
    client,
    '/api/3/action/package_show?id=${_encodeValue(text)}',
  );
  if (reply.status == 404) return null;
  final body = jsonOf(reply.text, numberKey: client.numberKey);
  final result = _envelopeResult(fn, body, client.numberKey);
  final tags = [
    for (final raw in result.array('tags'))
      Item(fn, raw, client.numberKey).text('name'),
  ];
  final resources = [
    for (final raw in result.array('resources'))
      _resourceOf(fn, raw, client.numberKey),
  ];
  return BndesDataset(
    id: result.text('id'),
    name: result.text('name'),
    title: result.text('title'),
    notes: result.textOrNull('notes'),
    link: _optLink(result, 'url'),
    organization: _orgTitle(fn, result, client.numberKey),
    licenseTitle: result.textOrNull('license_title'),
    modifiedAt: result.textOrNull('metadata_modified'),
    tags: tags,
    resources: resources,
  );
}
