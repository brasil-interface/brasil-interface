/// IPEADATA OData v4 client: series metadata and observations (ipeadata.R1 to
/// R8). Network: default host is `www.ipeadata.gov.br`.
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/iso_date.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Metadata record of one IPEADATA series (ipeadata.R3).
final class SeriesMetadata {
  /// Creates a metadata record.
  const new({
    required this.code,
    required this.name,
    required this.comment,
    required this.updatedAt,
    required this.base,
    required this.sourceAcronym,
    required this.sourceName,
    required this.sourceUrl,
    required this.frequency,
    required this.unit,
    required this.multiplier,
    required this.status,
    required this.themeCode,
    required this.countryCode,
    required this.numeric,
  });

  /// Series code (`SERCODIGO`).
  final String code;

  /// Series name (`SERNOME`).
  final String? name;

  /// Methodology comment (`SERCOMENTARIO`).
  final String? comment;

  /// Last update ISO timestamp (`SERATUALIZACAO`).
  final String? updatedAt;

  /// Database name (`BASNOME`).
  final String? base;

  /// Source acronym (`FNTSIGLA`).
  final String? sourceAcronym;

  /// Full source name (`FNTNOME`).
  final String? sourceName;

  /// Source URL (`FNTURL`).
  final String? sourceUrl;

  /// Periodicity (`PERNOME`).
  final String? frequency;

  /// Measurement unit (`UNINOME`).
  final String? unit;

  /// Multiplier (`MULNOME`).
  final String? multiplier;

  /// Series status (`SERSTATUS`).
  final String? status;

  /// Theme code (`TEMCODIGO`).
  final int themeCode;

  /// Country code (`PAICODIGO`).
  final String? countryCode;

  /// Whether observations are numeric (`SERNUMERICA`).
  final bool? numeric;
}

/// One observation of an IPEADATA time series (ipeadata.R4).
final class SeriesValue {
  /// Creates a series observation.
  const new({
    required this.code,
    required this.date,
    required this.value,
    required this.territoryLevel,
    required this.territoryCode,
  });

  /// Series code (`SERCODIGO`).
  final String code;

  /// ISO date `YYYY-MM-DD` from `VALDATA`.
  final String date;

  /// Plain decimal value from `VALVALOR`, or null when null (DEC-530).
  final String? value;

  /// Geographic level (`NIVNOME`).
  final String territoryLevel;

  /// Geographic code (`TERCODIGO`).
  final String territoryCode;
}

const String _baseUrl = 'https://www.ipeadata.gov.br';
const String _apiPrefix = '/api/odata4';
const int _int32Min = -2147483648;
const int _int32Max = 2147483647;
const int _maxExp = 324;
const String _unreserved =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
final RegExp _intPattern = RegExp(r'^(?:0|-?[1-9][0-9]*)$');
final RegExp _decimalToken = RegExp(
  r'^(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?$',
);
// The lookbehind keeps zeros inside a number from taking quadratic time.
final RegExp _zerosAfter = RegExp(r'(?<!0)0+$');
final RegExp _datePrefix = RegExp(r'^([0-9]{4}-[0-9]{2}-[0-9]{2})(?:$|T)');

String _seriesCodeOf(String fn, String value) {
  if (value.runes.length > 256) {
    throw badArgument(
      fn,
      'seriesCode',
      'ipeadata.R1',
      'seriesCode is over 256 code points',
    );
  }
  if (!wellFormed(value)) {
    throw BrasilInterfaceApiException(
      ErrorKind.invalidInput,
      fn,
      '$fn: seriesCode is not valid text',
      rule: 'ipeadata.R1',
      field: 'seriesCode',
    );
  }
  final text = trim(value);
  if (text.isEmpty) {
    throw badArgument(fn, 'seriesCode', 'ipeadata.R1', 'seriesCode is empty');
  }
  return text;
}

String _encodeLiteral(String text) {
  final out = StringBuffer();
  for (final b in utf8.encode(text.replaceAll("'", "''"))) {
    final c = String.fromCharCode(b);
    if (b < 0x80 && _unreserved.contains(c)) {
      out.write(c);
    } else {
      out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

Object? _requireKey(String fn, Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) throw mismatch(fn);
  return map[key];
}

bool? _optBool(String fn, Map<String, Object?> map, String key) {
  final value = _requireKey(fn, map, key);
  if (value == null) return null;
  if (value is bool) return value;
  throw mismatch(fn);
}

int _reqInt32(String fn, Item item, String key) {
  final text = item.decimal(key);
  if (!_intPattern.hasMatch(text)) throw mismatch(fn);
  final n = int.tryParse(text);
  if (n == null || n < _int32Min || n > _int32Max) throw mismatch(fn);
  return n;
}

String _isoDatePrefix(String fn, Item item, String key) {
  final raw = item.text(key);
  final m = _datePrefix.firstMatch(raw);
  if (m == null) throw mismatch(fn);
  final day = m.group(1)!;
  if (parseDay(day) == null) throw mismatch(fn);
  return day;
}

String? _plainDecimal(
  String fn,
  Map<String, Object?> map,
  String key,
  String numberKey,
) {
  final value = _requireKey(fn, map, key);
  if (value == null) return null;
  if (value is! Map<String, Object?> || value.length != 1) throw mismatch(fn);
  final token = value[numberKey];
  if (token is! String) throw mismatch(fn);
  final m = _decimalToken.firstMatch(token)!;
  final sign = m.group(1)!;
  final intPart = m.group(2)!;
  final fracPart = m.group(3) ?? '';
  final expStr = m.group(4);
  var exp = 0;
  if (expStr != null) {
    final parsed = int.tryParse(expStr);
    if (parsed == null || parsed < -_maxExp || parsed > _maxExp) {
      throw mismatch(fn);
    }
    exp = parsed;
  }
  final digits = intPart + fracPart;
  final point = intPart.length + exp;
  String out;
  if (point <= 0) {
    out = '0.${'0' * (-point)}$digits';
  } else if (point >= digits.length) {
    out = '$digits${'0' * (point - digits.length)}';
  } else {
    out = '${digits.substring(0, point)}.${digits.substring(point)}';
  }
  final dot = out.indexOf('.');
  if (dot >= 0) {
    var head = out.substring(0, dot).replaceFirst(RegExp('^0+'), '');
    if (head.isEmpty) head = '0';
    final tail = out.substring(dot + 1).replaceFirst(_zerosAfter, '');
    out = tail.isEmpty ? head : '$head.$tail';
  } else {
    out = out.replaceFirst(RegExp('^0+'), '');
    if (out.isEmpty) out = '0';
  }
  return out == '0' ? '0' : '$sign$out';
}

SeriesMetadata _metadataOf(String fn, Object? raw, String numberKey) {
  if (raw is! Map<String, Object?>) throw mismatch(fn);
  final item = Item(fn, raw, numberKey);
  return SeriesMetadata(
    code: item.text('SERCODIGO'),
    name: item.textOrNull('SERNOME'),
    comment: item.textOrNull('SERCOMENTARIO'),
    updatedAt: item.textOrNull('SERATUALIZACAO'),
    base: item.textOrNull('BASNOME'),
    sourceAcronym: item.textOrNull('FNTSIGLA'),
    sourceName: item.textOrNull('FNTNOME'),
    sourceUrl: item.textOrNull('FNTURL'),
    frequency: item.textOrNull('PERNOME'),
    unit: item.textOrNull('UNINOME'),
    multiplier: item.textOrNull('MULNOME'),
    status: item.textOrNull('SERSTATUS'),
    themeCode: _reqInt32(fn, item, 'TEMCODIGO'),
    countryCode: item.textOrNull('PAICODIGO'),
    numeric: _optBool(fn, raw, 'SERNUMERICA'),
  );
}

SeriesValue _valueOf(String fn, Object? raw, String numberKey) {
  if (raw is! Map<String, Object?>) throw mismatch(fn);
  final item = Item(fn, raw, numberKey);
  return SeriesValue(
    code: item.text('SERCODIGO'),
    date: _isoDatePrefix(fn, item, 'VALDATA'),
    value: _plainDecimal(fn, raw, 'VALVALOR', numberKey),
    territoryLevel: item.text('NIVNOME'),
    territoryCode: item.text('TERCODIGO'),
  );
}

/// Metadata of one series by code, or null when not found (ipeadata.R3, R5).
Future<SeriesMetadata?> getMetadata(
  String seriesCode, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'ipeadata.getMetadata';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final code = _encodeLiteral(_seriesCodeOf(fn, seriesCode));
  final body = await getJson(
    client,
    "$_apiPrefix/Metadados('$code')",
    keepNumbers: true,
    notFoundRule: 'ipeadata.R6',
  );
  final rows = Item(fn, body, client.numberKey).array('value');
  if (rows.isEmpty) return null;
  if (rows.length != 1) throw mismatch(fn);
  return _metadataOf(fn, rows.single, client.numberKey);
}

/// Every observation of one series by code, in service order (ipeadata.R4, R5).
Future<List<SeriesValue>> getValues(
  String seriesCode, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'ipeadata.getValues';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final code = _encodeLiteral(_seriesCodeOf(fn, seriesCode));
  final body = await getJson(
    client,
    "$_apiPrefix/ValoresSerie(SERCODIGO='$code')",
    keepNumbers: true,
    notFoundRule: 'ipeadata.R6',
  );
  return [
    for (final raw in Item(fn, body, client.numberKey).array('value'))
      _valueOf(fn, raw, client.numberKey),
  ];
}
