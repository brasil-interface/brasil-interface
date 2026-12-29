/// Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA
/// (siconfi.R1 to R10). Default host: `apidatalake.tesouro.gov.br`.
library;

import 'dart:convert';

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Statement type for RREO and RGF queries (DEC-523).
enum StatementType { standard, simplified }

/// Periodicity for RGF queries (DEC-523).
enum Periodicity { quadrimestral, semestral }

/// One federative entity from `/entes` (siconfi.R3).
final class SiconfiEntity {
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

  final int ibgeCode;
  final String name;
  final bool isCapital;
  final String region;
  final String? uf;
  final String sphere;
  final int year;
  final int population;
  final String cnpj;
}

/// One row from `/rreo` (siconfi.R4).
final class RreoEntry {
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

  final int year;
  final String statementType;
  final int period;
  final String periodicity;
  final String institution;
  final int ibgeCode;
  final String uf;
  final int population;
  final String annex;
  final String sphere;
  final String label;
  final String column;
  final String accountCode;
  final String account;
  final String value;
}

/// One row from `/rgf` (siconfi.R5).
final class RgfEntry {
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

  final int year;
  final int period;
  final String periodicity;
  final String institution;
  final int ibgeCode;
  final String uf;
  final String power;
  final int population;
  final String annex;
  final String sphere;
  final String label;
  final String column;
  final String accountCode;
  final String account;
  final String value;
}

/// One row from `/dca` (siconfi.R6).
final class DcaEntry {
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

  final int year;
  final String institution;
  final int ibgeCode;
  final String uf;
  final String annex;
  final String label;
  final String column;
  final String accountCode;
  final String account;
  final String value;
  final int population;
}

const String _baseUrl = 'https://apidatalake.tesouro.gov.br';
const String _prefix = '/ords/siconfi/tt';
const int _maxPages = 20;
const int _yearMin = 1;
const int _yearMax = 9999;
const int _entityMin = 1;
const int _entityMax = 9999999;
const Set<String> _powers = {'E', 'L', 'J', 'M', 'D'};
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

int _wholeArg(String fn, String field, String rule, int value, int lo, int hi) {
  if (value < lo || value > hi) {
    throw badArgument(fn, field, rule, '$field must be between $lo and $hi');
  }
  return value;
}

String? _annexOpt(String fn, String? value) {
  if (value == null) return null;
  if (value.runes.length > 256) {
    throw badArgument(fn, 'annex', 'siconfi.R7', 'annex is over 256 code points');
  }
  final text = trim(value);
  if (text.isEmpty) {
    throw badArgument(fn, 'annex', 'siconfi.R7', 'annex is empty');
  }
  return text;
}

String _powerArg(String fn, String value) {
  if (value.runes.length > 256) {
    throw badArgument(fn, 'power', 'siconfi.R5', 'power is over 256 code points');
  }
  final text = trim(value).toUpperCase();
  if (!_powers.contains(text)) {
    throw badArgument(fn, 'power', 'siconfi.R5', 'power must be E, L, J, M or D');
  }
  return text;
}

BrasilInterfaceApiException _upstream(String fn, String rule, String message) =>
    BrasilInterfaceApiException(ErrorKind.upstream, fn, '$fn: $message', rule: rule);

Future<List<Object?>> _fetchAll(Client client, String fn, String path) async {
  final out = <Object?>[];
  var offset = 0;
  final sep = path.contains('?') ? '&' : '?';
  for (var page = 0; page < _maxPages; page++) {
    final pagePath = offset == 0 ? path : '$path${sep}offset=$offset';
    final body = await getJson(
      client,
      pagePath,
      keepNumbers: true,
      notFoundRule: 'siconfi.R9',
    );
    if (body is! Map<Object?, Object?>) {
      throw _upstream(fn, 'siconfi.R2', 'reply missing items or hasMore');
    }
    final hasMore = body['hasMore'];
    if (!body.containsKey('items') || hasMore is! bool) {
      throw _upstream(fn, 'siconfi.R2', 'reply missing items or hasMore');
    }
    final items = Item(fn, body, client.numberKey).array('items');
    if (hasMore && items.isEmpty) {
      throw _upstream(fn, 'siconfi.R2', 'empty page with hasMore=true');
    }
    out.addAll(items);
    if (!hasMore) return out;
    offset += items.length;
  }
  throw _upstream(fn, 'siconfi.R2', 'too many pages');
}

bool _capitalOf(String fn, String raw) {
  final text = trim(raw);
  if (text == '1') return true;
  if (text == '0') return false;
  throw _upstream(fn, 'siconfi.R3', 'invalid capital flag');
}

SiconfiEntity _entityOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  return SiconfiEntity(
    ibgeCode: row.whole('cod_ibge'),
    name: row.text('ente'),
    isCapital: _capitalOf(fn, row.text('capital')),
    region: row.text('regiao'),
    uf: row.textOrNull('uf'),
    sphere: row.text('esfera'),
    year: row.whole('exercicio'),
    population: row.whole('populacao'),
    cnpj: row.text('cnpj'),
  );
}

RreoEntry _rreoOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  return RreoEntry(
    year: row.whole('exercicio'),
    statementType: row.text('demonstrativo'),
    period: row.whole('periodo'),
    periodicity: row.text('periodicidade'),
    institution: row.text('instituicao'),
    ibgeCode: row.whole('cod_ibge'),
    uf: row.text('uf'),
    population: row.whole('populacao'),
    annex: row.text('anexo'),
    sphere: row.text('esfera'),
    label: row.text('rotulo'),
    column: row.text('coluna'),
    accountCode: row.text('cod_conta'),
    account: row.text('conta'),
    value: row.decimal('valor'),
  );
}

RgfEntry _rgfOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  return RgfEntry(
    year: row.whole('exercicio'),
    period: row.whole('periodo'),
    periodicity: row.text('periodicidade'),
    institution: row.text('instituicao'),
    ibgeCode: row.whole('cod_ibge'),
    uf: row.text('uf'),
    power: row.text('co_poder'),
    population: row.whole('populacao'),
    annex: row.text('anexo'),
    sphere: row.text('esfera'),
    label: row.text('rotulo'),
    column: row.text('coluna'),
    accountCode: row.text('cod_conta'),
    account: row.text('conta'),
    value: row.decimal('valor'),
  );
}

DcaEntry _dcaOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  return DcaEntry(
    year: row.whole('exercicio'),
    institution: row.text('instituicao'),
    ibgeCode: row.whole('cod_ibge'),
    uf: row.text('uf'),
    annex: row.text('anexo'),
    label: row.text('rotulo'),
    column: row.text('coluna'),
    accountCode: row.text('cod_conta'),
    account: row.text('conta'),
    value: row.decimal('valor'),
    population: row.whole('populacao'),
  );
}

/// Lists the federative entities registered in SICONFI (`/entes`).
Future<List<SiconfiEntity>> listEntities({
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'siconfi.listEntities';
  final client = clientOf(fn, _baseUrl, baseUrl: baseUrl, timeout: timeout, userAgent: userAgent);
  final rows = await _fetchAll(client, fn, '$_prefix/entes');
  return [for (final r in rows) _entityOf(fn, r, client.numberKey)];
}

/// Queries rows from the Summary Budget Execution Report (`/rreo`).
Future<List<RreoEntry>> getRreo(
  int year,
  int period,
  int entityCode, {
  StatementType statementType = StatementType.standard,
  String? annex,
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'siconfi.getRreo';
  final client = clientOf(fn, _baseUrl, baseUrl: baseUrl, timeout: timeout, userAgent: userAgent);
  final cleanAnnex = _annexOpt(fn, annex);
  final y = _wholeArg(fn, 'year', 'siconfi.R4', year, _yearMin, _yearMax);
  final p = _wholeArg(fn, 'period', 'siconfi.R4', period, 1, 6);
  final e = _wholeArg(fn, 'entityCode', 'siconfi.R4', entityCode, _entityMin, _entityMax);
  final stmt = statementType == StatementType.simplified ? 'RREO Simplificado' : 'RREO';
  var path =
      '$_prefix/rreo?an_exercicio=$y&nr_periodo=$p&co_tipo_demonstrativo=${_encodeValue(stmt)}&id_ente=$e';
  if (cleanAnnex != null) path += '&no_anexo=${_encodeValue(cleanAnnex)}';
  final rows = await _fetchAll(client, fn, path);
  return [for (final r in rows) _rreoOf(fn, r, client.numberKey)];
}

/// Queries rows from the Fiscal Management Report (`/rgf`).
Future<List<RgfEntry>> getRgf(
  int year,
  int period,
  int entityCode,
  String power, {
  Periodicity periodicity = Periodicity.quadrimestral,
  StatementType statementType = StatementType.standard,
  String? annex,
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'siconfi.getRgf';
  final client = clientOf(fn, _baseUrl, baseUrl: baseUrl, timeout: timeout, userAgent: userAgent);
  final cleanAnnex = _annexOpt(fn, annex);
  final semestral = periodicity == Periodicity.semestral;
  final per = semestral ? 'S' : 'Q';
  final pMax = semestral ? 2 : 3;
  final stmt = statementType == StatementType.simplified ? 'RGF Simplificado' : 'RGF';
  final y = _wholeArg(fn, 'year', 'siconfi.R5', year, _yearMin, _yearMax);
  final p = _wholeArg(fn, 'period', 'siconfi.R5', period, 1, pMax);
  final e = _wholeArg(fn, 'entityCode', 'siconfi.R5', entityCode, _entityMin, _entityMax);
  final pw = _powerArg(fn, power);
  var path =
      '$_prefix/rgf?an_exercicio=$y&in_periodicidade=$per&nr_periodo=$p'
      '&co_tipo_demonstrativo=${_encodeValue(stmt)}&co_poder=$pw&id_ente=$e';
  if (cleanAnnex != null) path += '&no_anexo=${_encodeValue(cleanAnnex)}';
  final rows = await _fetchAll(client, fn, path);
  return [for (final r in rows) _rgfOf(fn, r, client.numberKey)];
}

/// Queries rows from the Annual Accounts Statement (`/dca`).
Future<List<DcaEntry>> getDca(
  int year,
  int entityCode, {
  String? annex,
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'siconfi.getDca';
  final client = clientOf(fn, _baseUrl, baseUrl: baseUrl, timeout: timeout, userAgent: userAgent);
  final cleanAnnex = _annexOpt(fn, annex);
  final y = _wholeArg(fn, 'year', 'siconfi.R6', year, _yearMin, _yearMax);
  final e = _wholeArg(fn, 'entityCode', 'siconfi.R6', entityCode, _entityMin, _entityMax);
  var path = '$_prefix/dca?an_exercicio=$y&id_ente=$e';
  if (cleanAnnex != null) path += '&no_anexo=${_encodeValue(cleanAnnex)}';
  final rows = await _fetchAll(client, fn, path);
  return [for (final r in rows) _dcaOf(fn, r, client.numberKey)];
}
