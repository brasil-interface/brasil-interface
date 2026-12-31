/// PNCP (Portal Nacional de Contratações Públicas) public API client
/// (pncp.R1 to R9). Endpoint discovery referenced
/// `github.com/Mcp-Brasil/mcp-brasil` (MIT); no code was copied.
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/iso_date.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Query parameters for [listTenders] (pncp.R2).
final class TenderQuery {
  /// Creates a query.
  const new({
    required this.startDate,
    required this.endDate,
    required this.modality,
    this.page,
  });

  /// Publication start date as ISO `YYYY-MM-DD`.
  final String startDate;

  /// Publication end date as ISO `YYYY-MM-DD`.
  final String endDate;

  /// PNCP modality code (`1` to `9999`).
  final int modality;

  /// Optional 1-based page number (defaults to `1`).
  final int? page;
}

/// Public procurement notice summary returned by [listTenders] (pncp.R4).
final class Tender {
  /// Creates a tender.
  const new({
    required this.controlNumber,
    required this.purchaseNumber,
    required this.year,
    required this.process,
    required this.organCnpj,
    required this.organName,
    required this.unitName,
    required this.municipality,
    required this.uf,
    required this.modalityId,
    required this.modalityName,
    required this.status,
    required this.description,
    required this.estimatedTotal,
    required this.publishedAt,
  });

  /// Unique PNCP control number.
  final String controlNumber;

  /// Purchase number.
  final String purchaseNumber;

  /// Purchase year.
  final int year;

  /// Optional administrative process identifier.
  final String? process;

  /// Contracting organ CNPJ.
  final String organCnpj;

  /// Contracting organ legal name.
  final String organName;

  /// Contracting unit name.
  final String unitName;

  /// Municipality name.
  final String municipality;

  /// State abbreviation (UF).
  final String uf;

  /// Modality code.
  final int modalityId;

  /// Modality name.
  final String modalityName;

  /// Publication status name.
  final String status;

  /// Procurement object description.
  final String description;

  /// Optional estimated total amount as decimal text.
  final String? estimatedTotal;

  /// Publication timestamp.
  final String publishedAt;
}

/// One page of [Tender] notices (pncp.R4).
final class TenderPage {
  /// Creates a page.
  const new({required this.items, required this.hasMore});

  /// Notices in service order.
  final List<Tender> items;

  /// Whether another page exists.
  final bool hasMore;
}

/// Public government organ metadata returned by [getOrgan] (pncp.R6).
final class Organ {
  /// Creates an organ.
  const new({
    required this.cnpj,
    required this.legalName,
    required this.tradeName,
    required this.legalNatureCode,
    required this.legalNature,
    required this.sphere,
    required this.power,
    required this.status,
    required this.active,
    required this.validated,
  });

  /// 14-digit CNPJ.
  final String cnpj;

  /// Legal name (`razaoSocial`).
  final String legalName;

  /// Optional trade name.
  final String? tradeName;

  /// Optional legal nature code.
  final String? legalNatureCode;

  /// Optional legal nature description.
  final String? legalNature;

  /// Optional government sphere code.
  final String? sphere;

  /// Optional branch/power code.
  final String? power;

  /// Optional registration status.
  final String? status;

  /// Whether the organ is active.
  final bool active;

  /// Whether the organ record is validated.
  final bool validated;
}

const String _baseUrl = 'https://pncp.gov.br';
const int _pageSize = 10;
const int _modalityMax = 9999;
const int _wholeMax = 9007199254740991;
final RegExp _isoDay = RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$');
final RegExp _wholeText = RegExp(r'^[0-9]+$');
final RegExp _cnpjSeps = RegExp(r'[./\- ]');
final RegExp _cnpjDigits = RegExp(r'^[0-9A-Za-z]{12}[0-9]{2}$');

int _parseDate(String fn, String field, String value) {
  if (!_isoDay.hasMatch(value)) {
    throw badInput(fn, field, 'pncp.R2', '$field is not an ISO date');
  }
  final day = parseDay(value);
  if (day == null) {
    throw badInput(fn, field, 'pncp.R2', '$field is not an ISO date');
  }
  return day;
}

String _cnpjOf(String fn, String value) {
  final digits = trim(underCap(fn, 'cnpj', value, rule: 'pncp.R5'))
      .replaceAll(_cnpjSeps, '');
  if (!_cnpjDigits.hasMatch(digits)) {
    throw badArgument(
      fn,
      'cnpj',
      'pncp.R5',
      'cnpj must be 12 alphanumeric characters and 2 digits',
    );
  }
  return digits.toUpperCase();
}

int _wholeOf(String fn, Object? value, String numberKey) {
  if (value is! Map<Object?, Object?> || value.length != 1) {
    throw mismatch(fn);
  }
  final text = value[numberKey];
  if (text is! String || !_wholeText.hasMatch(text)) {
    throw mismatch(fn);
  }
  final parsed = int.tryParse(text);
  if (parsed == null || parsed > _wholeMax) {
    throw mismatch(fn);
  }
  return parsed;
}

String? _optStr(Map<Object?, Object?> row, Item item, String key) =>
    !row.containsKey(key) || row[key] == null ? null : item.text(key);

bool _boolOf(String fn, Map<Object?, Object?> row, String key) {
  final value = row[key];
  if (value is! bool) throw mismatch(fn);
  return value;
}

Object? _decode(String fn, String text, {String? numberKey}) {
  try {
    return jsonDecode(
      numberKey == null ? text : numbersAsText(text, numberKey),
    );
  } on FormatException {
    throw mismatch(fn);
  }
}

Tender _tenderOf(String fn, Object? raw, String numberKey) {
  if (raw is! Map<Object?, Object?>) throw mismatch(fn);
  final item = Item(fn, raw, numberKey);
  final organ = item.item('orgaoEntidade');
  final unit = item.item('unidadeOrgao');
  final est =
      !_rowHas(raw, 'valorTotalEstimado') || raw['valorTotalEstimado'] == null
      ? null
      : item.decimal('valorTotalEstimado');
  return Tender(
    controlNumber: item.text('numeroControlePNCP'),
    purchaseNumber: item.text('numeroCompra'),
    year: _wholeOf(fn, raw['anoCompra'], numberKey),
    process: _optStr(raw, item, 'processo'),
    organCnpj: organ.text('cnpj'),
    organName: organ.text('razaoSocial'),
    unitName: unit.text('nomeUnidade'),
    municipality: unit.text('municipioNome'),
    uf: unit.text('ufSigla'),
    modalityId: _wholeOf(fn, raw['modalidadeId'], numberKey),
    modalityName: item.text('modalidadeNome'),
    status: item.text('situacaoCompraNome'),
    description: item.text('objetoCompra'),
    estimatedTotal: est,
    publishedAt: item.text('dataPublicacaoPncp'),
  );
}

bool _rowHas(Map<Object?, Object?> row, String key) => row.containsKey(key);

bool _hasMoreOf(String fn, Map<Object?, Object?> body, String numberKey) {
  if (body.containsKey('paginasRestantes') &&
      body['paginasRestantes'] != null) {
    return _wholeOf(fn, body['paginasRestantes'], numberKey) > 0;
  }
  if (body.containsKey('numeroPagina') && body.containsKey('totalPaginas')) {
    return _wholeOf(fn, body['numeroPagina'], numberKey) <
        _wholeOf(fn, body['totalPaginas'], numberKey);
  }
  throw mismatch(fn);
}

/// Lists one page of public procurement notices published on PNCP.
Future<TenderPage> listTenders(
  TenderQuery query, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'pncp.listTenders';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final startDay = _parseDate(fn, 'startDate', query.startDate);
  final endDay = _parseDate(fn, 'endDate', query.endDate);
  if (query.modality < 1 || query.modality > _modalityMax) {
    throw badArgument(
      fn,
      'modality',
      'pncp.R2',
      'modality must be in [1, 9999]',
    );
  }
  final page = query.page ?? 1;
  if (page < 1 || page > _wholeMax) {
    throw badArgument(fn, 'page', 'pncp.R2', 'page must be in [1, 2^53 - 1]');
  }
  if (startDay > endDay) {
    throw badArgument(
      fn,
      'endDate',
      'pncp.R2',
      'endDate must be on or after startDate',
    );
  }
  final start = isoDate(startDay).replaceAll('-', '');
  final end = isoDate(endDay).replaceAll('-', '');
  final path =
      '/api/consulta/v1/contratacoes/publicacao'
      '?dataInicial=$start&dataFinal=$end'
      '&codigoModalidadeContratacao=${query.modality}'
      '&pagina=$page&tamanhoPagina=$_pageSize';
  final reply = await get(client, path);
  if (reply.status == 404) {
    throw const BrasilInterfaceApiException(
      ErrorKind.notFound,
      fn,
      '$fn: HTTP 404',
      rule: 'pncp.R7',
    );
  }
  if (reply.status == 204) {
    return const TenderPage(items: [], hasMore: false);
  }
  final body = _decode(fn, reply.text, numberKey: client.numberKey);
  if (body is! Map<Object?, Object?> || body['data'] is! List<Object?>) {
    throw mismatch(fn);
  }
  final rows = body['data']! as List<Object?>;
  return TenderPage(
    items: [for (final row in rows) _tenderOf(fn, row, client.numberKey)],
    hasMore: _hasMoreOf(fn, body, client.numberKey),
  );
}

/// Looks up public metadata for a government organ by CNPJ, or null on 404.
Future<Organ?> getOrgan(
  String cnpj, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'pncp.getOrgan';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final digits = _cnpjOf(fn, cnpj);
  final reply = await get(
    client,
    '/api/pncp/v1/orgaos/$digits',
    refusal: (field: 'cnpj', rule: 'pncp.R5'),
  );
  if (reply.status == 404) return null;
  final body = _decode(fn, reply.text);
  if (body is! Map<Object?, Object?>) throw mismatch(fn);
  final item = Item(fn, body);
  return Organ(
    cnpj: item.text('cnpj'),
    legalName: item.text('razaoSocial'),
    tradeName: _optStr(body, item, 'nomeFantasia'),
    legalNatureCode: _optStr(body, item, 'codigoNaturezaJuridica'),
    legalNature: _optStr(body, item, 'descricaoNaturezaJuridica'),
    sphere: _optStr(body, item, 'esferaId'),
    power: _optStr(body, item, 'poderId'),
    status: _optStr(body, item, 'situacaoCadastral'),
    active: _boolOf(fn, body, 'statusAtivo'),
    validated: _boolOf(fn, body, 'validado'),
  );
}
