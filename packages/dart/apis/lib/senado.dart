/// Senado Federal Open Data API client (senado.R1 to R10). Network: the
/// default host is `legis.senado.leg.br`.
///
/// Import with a prefix:
/// `import 'package:brasil_interface_apis/senado.dart' as senado;`
library;

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/iso_date.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// Public identification details of a senator (senado.R5, senado.R6, DEC-512).
final class Senator {
  /// Creates a senator record.
  const new({
    required this.code,
    required this.name,
    required this.fullName,
    required this.gender,
    required this.party,
    required this.uf,
    required this.photo,
    required this.page,
    required this.email,
  });

  /// Senator numeric code as text.
  final String code;

  /// Parliamentary display name.
  final String name;

  /// Full legal name of the officeholder.
  final String fullName;

  /// Gender label as returned by the API.
  final String gender;

  /// Party abbreviation, or null.
  final String? party;

  /// State abbreviation (UF).
  final String uf;

  /// Official photo URL, or null.
  final String? photo;

  /// Official Senate profile URL, or null.
  final String? page;

  /// Institutional Senate e-mail, or null.
  final String? email;

  @override
  String toString() => 'Senator(code: $code, name: $name, uf: $uf)';
}

/// Legislative matter returned by `/dadosabertos/processo` (senado.R7).
final class Matter {
  /// Creates a matter record.
  const new({
    required this.id,
    required this.code,
    required this.identification,
    required this.inProgress,
    required this.documentType,
    required this.summary,
    required this.author,
    required this.presentedOn,
    required this.currentStatus,
    required this.document,
  });

  /// Senate process identifier.
  final int id;

  /// Legacy matter numeric code (`codigoMateria`).
  final int code;

  /// Human-readable identification (e.g. `PL 4507/2023`).
  final String identification;

  /// Whether the matter is currently in progress.
  final bool inProgress;

  /// Document type label, or null.
  final String? documentType;

  /// Matter summary text, or null.
  final String? summary;

  /// Matter author text, or null.
  final String? author;

  /// Presentation ISO date (`YYYY-MM-DD`), or null.
  final String? presentedOn;

  /// Current status label, or null.
  final String? currentStatus;

  /// Official initial document URL, or null.
  final String? document;

  @override
  String toString() =>
      'Matter(id: $id, code: $code, identification: $identification, '
      'inProgress: $inProgress)';
}

const String _baseUrl = 'https://legis.senado.leg.br';
const int _maxCode = 9007199254740991;

void _checkCode(String fn, int code) {
  if (code < 1 || code > _maxCode) {
    throw badArgument(
      fn,
      'code',
      'senado.R1',
      'code must be an integer from 1 to 2^53 - 1',
    );
  }
}

Map<String, Object?> _asMap(String fn, Object? value) {
  if (value is Map<String, Object?>) return value;
  throw mismatch(fn);
}

int _reqInt(String fn, Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int && value >= 1 && value <= _maxCode) return value;
  throw mismatch(fn);
}

String _reqStr(String fn, Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is String) return value;
  throw mismatch(fn);
}

String? _optStr(String fn, Map<String, Object?>? map, String key) {
  if (map == null) return null;
  final value = map[key];
  if (value == null) return null;
  if (value is String) return value;
  throw mismatch(fn);
}

String? _optDate(String fn, Map<String, Object?>? map, String key) {
  final value = _optStr(fn, map, key);
  if (value != null && parseDay(value) == null) throw mismatch(fn);
  return value;
}

Senator _senatorOf(String fn, Object? holder) {
  final ip = _asMap(fn, _asMap(fn, holder)['IdentificacaoParlamentar']);
  return Senator(
    code: _reqStr(fn, ip, 'CodigoParlamentar'),
    name: _reqStr(fn, ip, 'NomeParlamentar'),
    fullName: _reqStr(fn, ip, 'NomeCompletoParlamentar'),
    gender: _reqStr(fn, ip, 'SexoParlamentar'),
    party: _optStr(fn, ip, 'SiglaPartidoParlamentar'),
    uf: _reqStr(fn, ip, 'UfParlamentar'),
    photo: _optStr(fn, ip, 'UrlFotoParlamentar'),
    page: _optStr(fn, ip, 'UrlPaginaParlamentar'),
    email: _optStr(fn, ip, 'EmailParlamentar'),
  );
}

Matter _matterOf(String fn, Object? raw) {
  final m = _asMap(fn, raw);
  final tram = _reqStr(fn, m, 'tramitando');
  final inProgress = switch (tram) {
    'Sim' => true,
    'Não' => false,
    _ => throw mismatch(fn),
  };
  return Matter(
    id: _reqInt(fn, m, 'id'),
    code: _reqInt(fn, m, 'codigoMateria'),
    identification: _reqStr(fn, m, 'identificacao'),
    inProgress: inProgress,
    documentType: _optStr(fn, m, 'tipoDocumento'),
    summary: _optStr(fn, m, 'ementa'),
    author: _optStr(fn, m, 'autoria'),
    presentedOn: _optDate(fn, m, 'dataApresentacao'),
    currentStatus: _optStr(fn, m, 'situacaoAtual'),
    document: _optStr(fn, m, 'urlDocumento'),
  );
}

/// List senators currently in office (senado.R2, senado.R5).
Future<List<Senator>> listSenators({
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'senado.listSenators';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final body = _asMap(
    fn,
    await getJson(
      client,
      '/dadosabertos/senador/lista/atual.json',
      notFoundRule: 'senado.R8',
    ),
  );
  final root = _asMap(fn, body['ListaParlamentarEmExercicio']);
  final ps = _asMap(fn, root['Parlamentares']);
  final list = ps['Parlamentar'];
  if (list is! List<Object?>) throw mismatch(fn);
  return [for (final item in list) _senatorOf(fn, item)];
}

/// Look up a senator by numeric code; returns null when absent on HTTP 200
/// (senado.R1, senado.R3, senado.R6, DEC-511).
Future<Senator?> getSenator(
  int code, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'senado.getSenator';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  _checkCode(fn, code);
  final body = _asMap(
    fn,
    await getJson(
      client,
      '/dadosabertos/senador/$code.json',
      notFoundRule: 'senado.R8',
    ),
  );
  final det = _asMap(fn, body['DetalheParlamentar']);
  final parl = det['Parlamentar'];
  return parl == null ? null : _senatorOf(fn, parl);
}

/// Look up a legislative matter by numeric code; returns null on `[]` and
/// throws upstream on more than one row (senado.R1, senado.R4, senado.R7,
/// DEC-511).
Future<Matter?> getMatter(
  int code, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'senado.getMatter';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  _checkCode(fn, code);
  final rows = await getJson(
    client,
    '/dadosabertos/processo?codigoMateria=$code',
    notFoundRule: 'senado.R8',
  );
  if (rows is! List<Object?>) throw mismatch(fn);
  if (rows.isEmpty) return null;
  if (rows.length > 1) throw mismatch(fn);
  return _matterOf(fn, rows.first);
}
