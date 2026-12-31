/// Câmara dos Deputados Dados Abertos API v2 client (camara.R1 to R10).
library;

import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/reply.dart';
import 'package:brasil_interface_apis/src/text.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;

/// One federal deputy row from `GET /api/v2/deputados` (camara.R5).
final class DeputySummary {
  /// Creates a deputy summary.
  const new({
    required this.id,
    required this.name,
    required this.party,
    required this.uf,
    required this.legislature,
    required this.photo,
    required this.email,
  });

  /// Deputy identifier.
  final int id;

  /// Parliamentary name.
  final String name;

  /// Party acronym.
  final String party;

  /// State UF code.
  final String uf;

  /// Legislature identifier.
  final int legislature;

  /// Official photo URL, or null.
  final String? photo;

  /// Official institutional email, or null.
  final String? email;
}

/// Public details of one deputy from `GET /api/v2/deputados/{deputyId}` (R6).
final class Deputy {
  /// Creates a deputy detail record.
  const new({
    required this.id,
    required this.name,
    required this.civilName,
    required this.party,
    required this.uf,
    required this.legislature,
    required this.status,
    required this.email,
    required this.photo,
    required this.education,
    required this.birthUf,
    required this.birthCity,
    required this.website,
  });

  /// Deputy identifier.
  final int id;

  /// Parliamentary name.
  final String name;

  /// Civil name.
  final String civilName;

  /// Party acronym.
  final String party;

  /// State UF code.
  final String uf;

  /// Legislature identifier.
  final int legislature;

  /// Mandate status, or null.
  final String? status;

  /// Official institutional email, or null.
  final String? email;

  /// Official photo URL, or null.
  final String? photo;

  /// Education level, or null.
  final String? education;

  /// Birth UF code, or null.
  final String? birthUf;

  /// Birth municipality, or null.
  final String? birthCity;

  /// Website URL, or null.
  final String? website;
}

/// One legislative bill row from `GET /api/v2/proposicoes` (camara.R7).
final class BillSummary {
  /// Creates a bill summary.
  const new({
    required this.id,
    required this.billType,
    required this.typeCode,
    required this.number,
    required this.year,
    required this.summary,
    required this.presentedAt,
  });

  /// Bill identifier.
  final int id;

  /// Bill type acronym (e.g. `PEC`, `PL`).
  final String billType;

  /// Numeric bill type code.
  final int typeCode;

  /// Bill number.
  final int number;

  /// Bill year.
  final int year;

  /// Short summary (`ementa`).
  final String summary;

  /// Presentation timestamp, or null.
  final String? presentedAt;
}

/// One page of legislative bills from `GET /api/v2/proposicoes` (camara.R7).
final class BillPage {
  /// Creates a page of bill summaries.
  const new({required this.items, required this.hasMore});

  /// Bills on this page, in service order.
  final List<BillSummary> items;

  /// True when the API reply includes a `next` link.
  final bool hasMore;
}

/// Public details of one legislative bill from `GET /api/v2/proposicoes/{billId}`.
final class Bill {
  /// Creates a bill detail record.
  const new({
    required this.id,
    required this.billType,
    required this.typeCode,
    required this.number,
    required this.year,
    required this.summary,
    required this.presentedAt,
    required this.typeDescription,
    required this.detailedSummary,
    required this.keywords,
    required this.status,
    required this.statusBody,
    required this.fullText,
  });

  /// Bill identifier.
  final int id;

  /// Bill type acronym (e.g. `PEC`, `PL`).
  final String billType;

  /// Numeric bill type code.
  final int typeCode;

  /// Bill number.
  final int number;

  /// Bill year.
  final int year;

  /// Short summary (`ementa`).
  final String summary;

  /// Presentation timestamp, or null.
  final String? presentedAt;

  /// Full description of the bill type, or null.
  final String? typeDescription;

  /// Detailed summary, or null.
  final String? detailedSummary;

  /// Keywords, or null.
  final String? keywords;

  /// Current status description, or null.
  final String? status;

  /// Current body acronym, or null.
  final String? statusBody;

  /// Full text URL, or null.
  final String? fullText;
}

const String _baseUrl = 'https://dadosabertos.camara.leg.br';
const int _maxId = 9007199254740991;
const int _minYear = 1900;
const int _maxYear = 2199;
final RegExp _billType = RegExp(r'^[A-Za-z]{1,10}$');

int _checkIntArg(
  String fn,
  String field,
  int value,
  int lo,
  int hi,
  String rule,
) {
  if (value < lo || value > hi) {
    throw badArgument(fn, field, rule, '$field is out of range');
  }
  return value;
}

String _billTypeOf(String fn, String value) {
  final text = trim(underCap(fn, 'billType', value, rule: 'camara.R3'));
  if (!_billType.hasMatch(text)) {
    throw badArgument(
      fn,
      'billType',
      'camara.R3',
      'billType must be 1 to 10 ASCII letters',
    );
  }
  return text.toUpperCase();
}

int _reqInt(String fn, Item item, String key, int lo) {
  final value = item.whole(key);
  if (value < lo) throw mismatch(fn);
  return value;
}

DeputySummary _deputySummaryOf(String fn, Item item) {
  return DeputySummary(
    id: _reqInt(fn, item, 'id', 1),
    name: item.text('nome'),
    party: item.text('siglaPartido'),
    uf: item.text('siglaUf'),
    legislature: _reqInt(fn, item, 'idLegislatura', 0),
    photo: item.optText('urlFoto'),
    email: item.optText('email'),
  );
}

Deputy _deputyOf(String fn, Item item) {
  final st = item.item('ultimoStatus');
  var email = st.optText('email');
  final cabinet = st.optItem('gabinete');
  if (email == null && cabinet != null) email = cabinet.optText('email');
  return Deputy(
    id: _reqInt(fn, item, 'id', 1),
    name: st.text('nome'),
    civilName: item.text('nomeCivil'),
    party: st.text('siglaPartido'),
    uf: st.text('siglaUf'),
    legislature: _reqInt(fn, st, 'idLegislatura', 0),
    status: st.optText('situacao'),
    email: email,
    photo: st.optText('urlFoto'),
    education: item.optText('escolaridade'),
    birthUf: item.optText('ufNascimento'),
    birthCity: item.optText('municipioNascimento'),
    website: item.optText('urlWebsite'),
  );
}

BillSummary _billSummaryOf(String fn, Item item) {
  return BillSummary(
    id: _reqInt(fn, item, 'id', 1),
    billType: item.text('siglaTipo'),
    typeCode: _reqInt(fn, item, 'codTipo', 0),
    number: _reqInt(fn, item, 'numero', 0),
    year: _reqInt(fn, item, 'ano', 0),
    summary: item.text('ementa'),
    presentedAt: item.optText('dataApresentacao'),
  );
}

Bill _billOf(String fn, Item item) {
  final procItem = item.optItem('statusProposicao');
  return Bill(
    id: _reqInt(fn, item, 'id', 1),
    billType: item.text('siglaTipo'),
    typeCode: _reqInt(fn, item, 'codTipo', 0),
    number: _reqInt(fn, item, 'numero', 0),
    year: _reqInt(fn, item, 'ano', 0),
    summary: item.text('ementa'),
    presentedAt: item.optText('dataApresentacao'),
    typeDescription: item.optText('descricaoTipo'),
    detailedSummary: item.optText('ementaDetalhada'),
    keywords: item.optText('keywords'),
    status: procItem?.optText('descricaoSituacao'),
    statusBody: procItem?.optText('siglaOrgao'),
    fullText: item.optText('urlInteiroTeor'),
  );
}

/// List federal deputies of one UF (up to 100 per call).
Future<List<DeputySummary>> listDeputies(
  String uf, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'camara.listDeputies';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final code = ufOf(fn, uf);
  final body = await getJson(
    client,
    '/api/v2/deputados?siglaUf=$code&itens=100&ordem=ASC&ordenarPor=nome',
    keepNumbers: true,
    notFoundRule: 'camara.R8',
  );
  return listOf(
    fn,
    Item(fn, body, client.numberKey).array('dados'),
    (row) => _deputySummaryOf(fn, row),
    numberKey: client.numberKey,
  );
}

/// Public details of one deputy by id, or null on HTTP 404.
Future<Deputy?> getDeputy(
  int deputyId, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'camara.getDeputy';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final id = _checkIntArg(fn, 'deputyId', deputyId, 1, _maxId, 'camara.R2');
  final reply = await get(client, '/api/v2/deputados/$id');
  if (reply.status == 404) return null;
  final body = jsonOf(reply.text, numberKey: client.numberKey);
  return _deputyOf(fn, Item(fn, body, client.numberKey).item('dados'));
}

bool _hasNextLink(String fn, Item root, String numberKey) {
  final rels = listOf(
    fn,
    root.array('links'),
    (link) => link.text('rel'),
    numberKey: numberKey,
  );
  return rels.contains('next');
}

/// List one page of legislative bills by type, year and page (up to 100/call).
Future<BillPage> listBills(
  String billType,
  int year,
  int page, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'camara.listBills';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final kind = _billTypeOf(fn, billType);
  final validYear = _checkIntArg(
    fn,
    'year',
    year,
    _minYear,
    _maxYear,
    'camara.R3',
  );
  final validPage = _checkIntArg(fn, 'page', page, 1, _maxId, 'camara.R3');
  final body = await getJson(
    client,
    '/api/v2/proposicoes?siglaTipo=$kind&ano=$validYear&pagina=$validPage&itens=100&ordem=ASC&ordenarPor=id',
    keepNumbers: true,
    notFoundRule: 'camara.R8',
  );
  final root = Item(fn, body, client.numberKey);
  return BillPage(
    items: listOf(
      fn,
      root.array('dados'),
      (row) => _billSummaryOf(fn, row),
      numberKey: client.numberKey,
    ),
    hasMore: _hasNextLink(fn, root, client.numberKey),
  );
}

/// Public details of one legislative bill by id, or null on HTTP 404.
Future<Bill?> getBill(
  int billId, {
  String? baseUrl,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'camara.getBill';
  final client = clientOf(
    fn,
    _baseUrl,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  final id = _checkIntArg(fn, 'billId', billId, 1, _maxId, 'camara.R2');
  final reply = await get(client, '/api/v2/proposicoes/$id');
  if (reply.status == 404) return null;
  final body = jsonOf(reply.text, numberKey: client.numberKey);
  return _billOf(fn, Item(fn, body, client.numberKey).item('dados'));
}
