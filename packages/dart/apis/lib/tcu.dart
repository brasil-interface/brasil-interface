/// TCU Open Data: public rulings and debarred legal entities (CNPJ)
/// (tcu.R1 to R9). Network: no key.
///
/// Import with a prefix:
/// `import 'package:brasil_interface_apis/tcu.dart' as tcu;`
library;

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/iso_date.dart';
import 'package:brasil_interface_apis/src/reply.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// One public TCU ruling (acórdão, tcu.R3).
final class Ruling {
  /// Creates a ruling.
  const new({
    required this.key,
    required this.type,
    required this.year,
    required this.title,
    required this.number,
    required this.minutesNumber,
    required this.panel,
    required this.sessionDate,
    required this.rapporteur,
    required this.status,
    required this.summary,
    required this.file,
    required this.pdf,
    required this.link,
  });

  /// Unique ruling key in TCU's database.
  final String key;

  /// Ruling type (e.g. `ACÓRDÃO DE RELAÇÃO`).
  final String type;

  /// Year the ruling was issued.
  final String year;

  /// Full ruling title.
  final String title;

  /// Ruling number within the year.
  final String number;

  /// Session minutes number, or null.
  final String? minutesNumber;

  /// Judging panel (e.g. `Plenário`).
  final String panel;

  /// ISO session date (`YYYY-MM-DD`).
  final String sessionDate;

  /// Rapporteur minister name.
  final String rapporteur;

  /// Ruling status (e.g. `OFICIALIZADO`).
  final String status;

  /// Summary text, or null.
  final String? summary;

  /// Editable DOC download URL, or null.
  final String? file;

  /// PDF download URL, or null.
  final String? pdf;

  /// Integrated jurisprudence search URL, or null.
  final String? link;
}

/// One debarred legal entity (CNPJ) sanctioned by TCU (tcu.R7).
final class DebarredCompany {
  /// Creates a debarred company record.
  const new({
    required this.caseNumber,
    required this.name,
    required this.cnpj,
    required this.municipality,
    required this.state,
    required this.rulingNumber,
    required this.rulingDate,
    required this.finalJudgmentDate,
    required this.sanctionEndDate,
    required this.deliberations,
    required this.tracking,
  });

  /// Formatted case number.
  final String caseNumber;

  /// Legal entity name.
  final String name;

  /// Formatted CNPJ, or null.
  final String? cnpj;

  /// Municipality, or null.
  final String? municipality;

  /// State abbreviation (UF), or null.
  final String? state;

  /// Formatted ruling identifier.
  final String rulingNumber;

  /// ISO ruling date (`YYYY-MM-DD`).
  final String rulingDate;

  /// ISO final judgment date (`YYYY-MM-DD`).
  final String finalJudgmentDate;

  /// ISO sanction end date (`YYYY-MM-DD`).
  final String sanctionEndDate;

  /// URL to case deliberations.
  final String deliberations;

  /// URL to case tracking page.
  final String tracking;
}

const String _rulingsBase = 'https://dados-abertos.apps.tcu.gov.br';
const String _rulingsPath = '/api/acordao/recupera-acordaos';
const String _debarredBase = 'https://certidoes.apps.tcu.gov.br';
const String _debarredPath = '/api/publico/responsaveis-inidoneos';
const int _maxOffset = 9007199254740991;
const int _maxLimit = 100;
final RegExp _brDate = RegExp(r'^([0-9]{2})/([0-9]{2})/([0-9]{4})$');

String _brDateOf(String fn, Item row, String field) {
  final match = _brDate.firstMatch(row.text(field));
  if (match == null) throw mismatch(fn);
  final iso = '${match[3]}-${match[2]}-${match[1]}';
  if (parseDay(iso) == null) throw mismatch(fn);
  return iso;
}

Ruling _rulingOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  return Ruling(
    key: row.text('key'),
    type: row.text('tipo'),
    year: row.text('anoAcordao'),
    title: row.text('titulo'),
    number: row.text('numeroAcordao'),
    minutesNumber: row.textOrNull('numeroAta'),
    panel: row.text('colegiado'),
    sessionDate: _brDateOf(fn, row, 'dataSessao'),
    rapporteur: row.text('relator'),
    status: row.text('situacao'),
    summary: row.textOrNull('sumario'),
    file: row.textOrNull('urlArquivo'),
    pdf: row.textOrNull('urlArquivoPdf'),
    link: row.textOrNull('urlAcordao'),
  );
}

DebarredCompany? _debarredOf(String fn, Object? raw, String numberKey) {
  final row = Item(fn, raw, numberKey);
  if (row.text('tipoRegistro') != 'CNPJ') return null;
  return DebarredCompany(
    caseNumber: row.text('numeroProcessoFormatado'),
    name: row.text('nome'),
    cnpj: row.textOrNull('numeroRegistro'),
    municipality: row.textOrNull('municipio'),
    state: row.textOrNull('uf'),
    rulingNumber: row.text('numeroAcordaoFormatado'),
    rulingDate: _brDateOf(fn, row, 'dataAcordao'),
    finalJudgmentDate: _brDateOf(fn, row, 'dataTransitoEmJulgado'),
    sanctionEndDate: _brDateOf(fn, row, 'dataFinalSancao'),
    deliberations: row.text('linkDeliberacoesProcesso'),
    tracking: row.text('linkAcompanhamentoProcesso'),
  );
}

/// List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9).
Future<List<Ruling>> listRulings(
  int offset,
  int limit, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'tcu.listRulings';
  final client = clientOf(
    fn,
    _rulingsBase,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  if (offset < 0 || offset > _maxOffset) {
    throw badArgument(fn, 'offset', 'tcu.R1', 'offset out of range');
  }
  if (limit < 1 || limit > _maxLimit) {
    throw badArgument(fn, 'limit', 'tcu.R2', 'limit must be between 1 and 100');
  }
  final body = await getJson(
    client,
    '$_rulingsPath?inicio=$offset&quantidade=$limit',
    notFoundRule: 'tcu.R5',
  );
  if (body is! List) throw mismatch(fn);
  return [for (final raw in body) _rulingOf(fn, raw, client.numberKey)];
}

/// List debarred legal entities (CNPJ) sanctioned by TCU via POST
/// (tcu.R6 to R8).
Future<List<DebarredCompany>> listDebarredCompanies({
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'tcu.listDebarredCompanies';
  final client = clientOf(
    fn,
    _debarredBase,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final reply = await post(client, _debarredPath, '{}');
  if (reply.status == 404) {
    throw const BrasilInterfaceApiException(
      ErrorKind.notFound,
      fn,
      '$fn: HTTP 404',
      rule: 'tcu.R8',
    );
  }
  final body = jsonOf(reply.text);
  if (body is! List) throw mismatch(fn);
  return [for (final raw in body) ?_debarredOf(fn, raw, client.numberKey)];
}
