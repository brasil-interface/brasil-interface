import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/text.dart';

const String _fn = 'ibgeSidra.query';
const String _baseUrl = 'https://apisidra.ibge.gov.br';
const int _maxClassifications = 10;
const String _headerNc = 'Nível Territorial (Código)';
const String _headerV = 'Valor';
final RegExp _digits = RegExp(r'^[0-9]+$');
final RegExp _territory = RegExp(r'^(?:all|[0-9]+(?:[,-][0-9]+)*)$');
final RegExp _variable = RegExp(r'^(?:all|allxp|[0-9]+(?:,[0-9]+)*)$');
final RegExp _period = RegExp(
  r'^(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)$',
);
final RegExp _decimal = RegExp(r'^-?[0-9]+(?:\.[0-9]+)?$');
final RegExp _rangeCode = RegExp(r'^[A-WY-Z]$');
final RegExp _dimName = RegExp(r'^D([0-9]+)N$');
const Map<String, String> _specialMarks = {
  '-': 'zero',
  '..': 'not_applicable',
  '...': 'not_available',
  'X': 'suppressed',
};

/// One classification filter in [SidraQuery.classifications].
class SidraClassificationFilter {
  /// Creates a classification filter for [id] and [categories].
  const new({required this.id, required this.categories});

  /// IBGE classification identifier (for example, `2` for sex).
  final String id;

  /// Category selector (`all` or comma/dash-separated codes).
  final String categories;
}

/// Query parameters for an IBGE SIDRA aggregate table (`ibgeSidra.R1`, `R2`).
class SidraQuery {
  /// Creates a SIDRA aggregate table query.
  const new({
    required this.table,
    required this.territoryLevel,
    required this.territory,
    required this.variable,
    required this.period,
    this.classifications,
  });

  /// Aggregate table code (digits).
  final String table;

  /// Territorial level code (digits).
  final String territoryLevel;

  /// Territory selector (`all` or comma/dash-separated codes).
  final String territory;

  /// Variable selector (`all`, `allxp`, or comma-separated codes).
  final String variable;

  /// Period selector (`all`, `last`, `first`, `last N`, `first N`, or codes).
  final String period;

  /// Optional list of up to 10 classification filters.
  final List<SidraClassificationFilter>? classifications;
}

/// One classification dimension returned on a SIDRA data row (`ibgeSidra.R4`).
class SidraCategory {
  /// Creates a returned classification category entry.
  const new({
    required this.classification,
    required this.code,
    required this.name,
  });

  /// Classification header name from the response header row (`D{k}N`).
  final String classification;

  /// Category code from the data row (`D{k}C`).
  final String code;

  /// Category label from the data row (`D{k}N`).
  final String name;
}

/// One data row returned by IBGE SIDRA (`ibgeSidra.R4`, `R5`).
class SidraValue {
  /// Creates a parsed SIDRA data row.
  const new({
    required this.levelCode,
    required this.levelName,
    required this.territoryCode,
    required this.territoryName,
    required this.variableCode,
    required this.variableName,
    required this.periodCode,
    required this.periodName,
    required this.unitCode,
    required this.unitName,
    required this.classifications,
    required this.value,
    required this.status,
    required this.rangeCode,
  });

  /// Territorial level code (`NC`).
  final String levelCode;

  /// Territorial level name (`NN`).
  final String levelName;

  /// Territory code (`D1C`).
  final String territoryCode;

  /// Territory name (`D1N`).
  final String territoryName;

  /// Variable code (`D2C`).
  final String variableCode;

  /// Variable name (`D2N`).
  final String variableName;

  /// Period code (`D3C`).
  final String periodCode;

  /// Period name (`D3N`).
  final String periodName;

  /// Optional unit code (`MC`).
  final String? unitCode;

  /// Optional unit name (`MN`).
  final String? unitName;

  /// All `D4+` classification dimensions returned by the table.
  final List<SidraCategory> classifications;

  /// Exact decimal text when numeric, or `null` when a special mark applies.
  final String? value;

  /// Official IBGE mark status when [value] is `null`.
  final String? status;

  /// Range letter (`A`-`Z`, except `X`) when [status] is `'range'`, or `null`.
  final String? rangeCode;
}

String _checkText(String field, String value, RegExp pattern) {
  if (!wellFormed(value)) {
    throw badArgument(_fn, field, 'ibgeSidra.R1', '$field must be valid text');
  }
  final text = trim(underCap(_fn, field, value, rule: 'ibgeSidra.R1'));
  if (text.isEmpty) {
    throw badArgument(_fn, field, 'ibgeSidra.R1', '$field is empty');
  }
  if (!pattern.hasMatch(text)) {
    throw badArgument(
      _fn,
      field,
      'ibgeSidra.R2',
      '$field has an invalid SIDRA value',
    );
  }
  return text;
}

String _reqStr(Map<String, Object?> row, String key) {
  final value = row[key];
  if (value is String) return value;
  throw mismatch(_fn);
}

String? _optStr(Map<String, Object?> row, String key) {
  final value = row[key];
  if (value == null) return null;
  if (value is String) return value.isEmpty ? null : value;
  throw mismatch(_fn);
}

const _maxIndex = 0x7fffffff;

List<(int, String)> _classificationSlots(Map<String, Object?> header) {
  final slots = <(int, String)>[];
  for (final entry in header.entries) {
    final match = _dimName.firstMatch(entry.key);
    if (match == null) continue;
    // An index over the range is the largest one, which no row has.
    final index = int.tryParse(match.group(1)!) ?? _maxIndex;
    if (index < 4) continue;
    final value = entry.value;
    if (value is! String) throw mismatch(_fn);
    slots.add((index, value));
  }
  slots.sort((a, b) => a.$1.compareTo(b.$1));
  return slots;
}

List<SidraValue> _parseBody(Object? body) {
  if (body is! List<Object?> || body.isEmpty) {
    throw mismatch(_fn);
  }
  final header = body.first;
  if (header is! Map<String, Object?> ||
      header['NC'] != _headerNc ||
      header['V'] != _headerV) {
    throw mismatch(_fn);
  }
  final slots = _classificationSlots(header);
  final out = <SidraValue>[];
  for (var i = 1; i < body.length; i++) {
    final row = body[i];
    if (row is! Map<String, Object?>) {
      throw mismatch(_fn);
    }
    final rawV = _reqStr(row, 'V');
    final mark = _specialMarks[rawV];
    final String? value;
    final String? status;
    final String? rangeCode;
    if (mark != null) {
      value = null;
      status = mark;
      rangeCode = null;
    } else if (_rangeCode.hasMatch(rawV)) {
      value = null;
      status = 'range';
      rangeCode = rawV;
    } else if (_decimal.hasMatch(rawV)) {
      value = rawV;
      status = null;
      rangeCode = null;
    } else {
      throw mismatch(_fn);
    }
    final classifications = [
      for (final slot in slots)
        SidraCategory(
          classification: slot.$2,
          code: _reqStr(row, 'D${slot.$1}C'),
          name: _reqStr(row, 'D${slot.$1}N'),
        ),
    ];
    out.add(
      SidraValue(
        levelCode: _reqStr(row, 'NC'),
        levelName: _reqStr(row, 'NN'),
        territoryCode: _reqStr(row, 'D1C'),
        territoryName: _reqStr(row, 'D1N'),
        variableCode: _reqStr(row, 'D2C'),
        variableName: _reqStr(row, 'D2N'),
        periodCode: _reqStr(row, 'D3C'),
        periodName: _reqStr(row, 'D3N'),
        unitCode: _optStr(row, 'MC'),
        unitName: _optStr(row, 'MN'),
        classifications: classifications,
        value: value,
        status: status,
        rangeCode: rangeCode,
      ),
    );
  }
  return out;
}

/// Queries an IBGE SIDRA aggregate table (`ibgeSidra.R1` to `R8`).
///
/// The live API enforces a limit of 100,000 values per request and returns HTTP
/// 400 (`invalid_input`) when exceeded.
Future<List<SidraValue>> query(
  SidraQuery input, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  final client = clientOf(
    _fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final table = _checkText('table', input.table, _digits);
  final level = _checkText('territoryLevel', input.territoryLevel, _digits);
  final territory = _checkText('territory', input.territory, _territory);
  final variable = _checkText('variable', input.variable, _variable);
  final period = _checkText('period', input.period, _period);
  final filters = input.classifications ?? const [];
  if (filters.length > _maxClassifications) {
    throw badArgument(
      _fn,
      'classifications',
      'ibgeSidra.R2',
      'classifications accepts at most $_maxClassifications entries',
    );
  }
  final encodedPeriod = period.replaceAll(' ', '%20');
  final path = StringBuffer(
    '/values/t/$table/n$level/$territory/v/$variable/p/$encodedPeriod',
  );
  for (final filter in filters) {
    final cid = _checkText('id', filter.id, _digits);
    final cats = _checkText('categories', filter.categories, _territory);
    path.write('/c$cid/$cats');
  }
  final body = await getJson(
    client,
    path.toString(),
    refusal: (field: 'query', rule: 'ibgeSidra.R6'),
    notFoundRule: 'ibgeSidra.R6',
  );
  return _parseBody(body);
}
