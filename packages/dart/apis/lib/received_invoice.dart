/// The invoices (NF-e) and events that the tax authority keeps for a company,
/// from `NFeDistribuicaoDFe` (receivedInvoice.R1 to R10). It needs the
/// company's own ICP-Brasil certificate.
library;

import 'dart:io';

import 'package:brasil_interface_apis/src/document_numbers.dart';
import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:brasil_interface_apis/src/received_invoice_document.dart';
import 'package:brasil_interface_apis/src/received_invoice_tls.dart';
import 'package:brasil_interface_apis/src/received_invoice_types.dart';
import 'package:brasil_interface_apis/src/text.dart';
import 'package:brasil_interface_apis/src/xml.dart';

export 'package:brasil_interface_apis/src/errors.dart'
    show BrasilInterfaceApiException, ErrorKind;
export 'package:brasil_interface_apis/src/received_invoice_types.dart';

const String _path = '/NFeDistribuicaoDFe/NFeDistribuicaoDFe.asmx';
const String _soap = 'http://schemas.xmlsoap.org/soap/envelope/';
const String _wsdl =
    'http://www.portalfiscal.inf.br/nfe/wsdl/NFeDistribuicaoDFe';
const Map<String, String> _headers = {
  'accept': 'text/xml',
  'content-type': 'text/xml; charset=utf-8',
  // SOAP 1.1, section 6.1.1, wants this header.
  'soapaction': '"$_wsdl/nfeDistDFeInteresse"',
};
const int _pageSize = 50;
const int _maxReply = 16 * mebibyte; // receivedInvoice.R4

final RegExp _fakeServer = RegExp(r'^https://127\.0\.0\.1:([1-9][0-9]{0,4})/$');
final RegExp _state = RegExp(r'^(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])$');
final RegExp _nsu = RegExp(r'^[0-9]{1,15}$');
// Not `[0-9]+`: that overflows the stack on some millions of digits.
final RegExp _digits = RegExp(r'^[0-9][0-9]*$');
final RegExp _allZeros = RegExp(r'^0+$');
final RegExp _zerosBefore = RegExp('^0*');
final RegExp _status = RegExp(r'^[0-9]{3}$');
final RegExp _refusedCertificate = RegExp(r'^(?:28[0-6]|47[23]|593)$');
final RegExp _refusedTaxId = RegExp(r'^(?:489|490)$');
final RegExp _refusedKey = RegExp(r'^(?:236|61[4-9]|632|64[01]|65[34])$');

/// The options of a call, checked.
typedef _Options = ({Client client, String? serverCaPem});

/// One of the three queries: the argument it is about, its value, its check and
/// the elements around it.
typedef _Query = ({
  String field,
  String value,
  String Function(String fn, String field, String value) check,
  String open,
  String close,
});

/// The `retDistDFeInt`, its documents (none for 137 and 217), and the value
/// asked for.
typedef _Answer = ({
  Element element,
  List<ReceivedDocument> documents,
  String asked,
});

/// Gives the next documents after an NSU, at most 50.
///
/// Keep [ReceivedInvoicePage.lastNsu] and send it as the next
/// [ListSinceRequest.afterNsu]. When [ReceivedInvoicePage.hasMore] is false,
/// wait one hour: a call before that, or out of order, blocks the CNPJ for one
/// hour, and each call during the block starts the hour again. After 60 days
/// without a call for a CPF or a base CNPJ (its first 8 characters) the service
/// stops giving it NSU, and what comes until the next call never gets one
/// (receivedInvoice.R7).
///
/// [baseUrl] is only for a fake server, `https://127.0.0.1:<port>/`, and needs
/// [serverCaPem], the only root trusted for it. [timeout] is for the whole
/// request.
Future<ReceivedInvoicePage> listSince(
  ListSinceRequest request, {
  String? baseUrl,
  String? serverCaPem,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'receivedInvoice.listSince';
  final options = _optionsOf(fn, baseUrl, serverCaPem, timeout, userAgent);
  final answer = await _ask(fn, options, request, (
    field: 'afterNsu',
    value: request.afterNsu ?? '0',
    check: _nsuOf,
    open: '<distNSU><ultNSU>',
    close: '</ultNSU></distNSU>',
  ));
  final lastNsu = _positionAt(answer.element, 'ultNSU');
  final maxNsu = _positionAt(answer.element, 'maxNSU');
  if (lastNsu == null || maxNsu == null) throw _badShape(fn);
  return ReceivedInvoicePage(
    documents: answer.documents,
    lastNsu: lastNsu,
    maxNsu: maxNsu,
    // Only a 138 has documents: after a 137 the caller waits, whatever its
    // numbers.
    hasMore:
        answer.documents.isNotEmpty && int.parse(lastNsu) < int.parse(maxNsu),
  );
}

/// Gives the document of one NSU, or null when there is none. The options are
/// the ones of [listSince].
///
/// The service allows 20 calls an hour: count the ones of [getByNsu] and
/// [getByKey] together (receivedInvoice.R7).
Future<ReceivedDocument?> getByNsu(
  GetByNsuRequest request, {
  String? baseUrl,
  String? serverCaPem,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'receivedInvoice.getByNsu';
  final options = _optionsOf(fn, baseUrl, serverCaPem, timeout, userAgent);
  final answer = await _ask(fn, options, request, (
    field: 'nsu',
    value: request.nsu,
    check: _nsuOf,
    open: '<consNSU><NSU>',
    close: '</NSU></consNSU>',
  ));
  final document = answer.documents.firstOrNull;
  final nsu = document?.nsu;
  if (nsu != null && !_isSameNumber(nsu, answer.asked)) throw _badShape(fn);
  return document;
}

/// Gives the invoice of one key, or null when there is none. The options are
/// the ones of [listSince].
///
/// The service allows 20 calls an hour: count the ones of [getByNsu] and
/// [getByKey] together (receivedInvoice.R7).
Future<ReceivedDocument?> getByKey(
  GetByKeyRequest request, {
  String? baseUrl,
  String? serverCaPem,
  Duration timeout = const Duration(seconds: 10),
  String? userAgent,
}) async {
  const fn = 'receivedInvoice.getByKey';
  final options = _optionsOf(fn, baseUrl, serverCaPem, timeout, userAgent);
  final answer = await _ask(fn, options, request, (
    field: 'key',
    value: request.key,
    check: _askedKeyOf,
    open: '<consChNFe><chNFe>',
    close: '</chNFe></consChNFe>',
  ));
  final document = answer.documents.firstOrNull;
  final key = document?.key;
  if (key != null && key != answer.asked) throw _badShape(fn);
  return document;
}

/// The options. The address is one of a closed list (receivedInvoice.R1).
_Options _optionsOf(
  String fn,
  String? baseUrl,
  String? serverCaPem,
  Duration timeout,
  String? userAgent,
) {
  const rule = 'receivedInvoice.R1';
  // Without baseUrl the address is the one of the environment, a field, checked
  // after these.
  final client = clientOf(
    fn,
    Environment.production.url,
    baseUrl: baseUrl,
    timeout: timeout,
    userAgent: userAgent,
  );
  // clientOf has checked the port.
  if (baseUrl != null && !_fakeServer.hasMatch(baseUrl)) {
    throw badArgument(
      fn,
      'baseUrl',
      rule,
      'baseUrl must be https://127.0.0.1:<port>/',
    );
  }
  if ((baseUrl == null) != (serverCaPem == null)) {
    throw badArgument(
      fn,
      'serverCaPem',
      rule,
      'baseUrl and serverCaPem go together',
    );
  }
  if (serverCaPem != null) {
    requireCertificates(fn, 'serverCaPem', rule, serverCaPem);
  }
  return (client: client, serverCaPem: serverCaPem);
}

/// Checks the fields in their order, sends one query and reads the reply
/// (receivedInvoice.R3, R4, R6).
Future<_Answer> _ask(
  String fn,
  _Options options,
  ReceivedInvoiceRequest given,
  _Query query,
) async {
  requireCertificates(
    fn,
    'certificatePem',
    'receivedInvoice.R2',
    given.certificatePem,
  );
  requireKey(fn, given.privateKeyPem);
  final taxId = _taxIdXml(fn, given.taxId);
  final asked = query.check(fn, query.field, query.value);
  final environment = given.environment ?? Environment.production;
  final state = _stateXml(fn, given.stateCode);
  // It needs two fields, so it comes after all of them (C-SIG-12).
  final tls = tlsOf(
    fn,
    given.certificatePem,
    given.privateKeyPem,
    options.serverCaPem,
  );
  // Every value here has passed a pattern of digits and capital letters: none
  // needs an escape.
  final body = [
    '<?xml version="1.0" encoding="utf-8"?>',
    '<soap:Envelope xmlns:soap="$_soap"><soap:Body>',
    '<nfeDistDFeInteresse xmlns="$_wsdl"><nfeDadosMsg>',
    '<distDFeInt xmlns="$nfe" versao="1.01">',
    '<tpAmb>${environment.code}</tpAmb>$state$taxId',
    '${query.open}$asked${query.close}',
    '</distDFeInt></nfeDadosMsg></nfeDistDFeInteresse>',
    '</soap:Body></soap:Envelope>',
  ].join();
  final client = options.client;
  final reply = await request(
    Client(
      fn: fn,
      baseUrl: options.serverCaPem == null ? environment.url : client.baseUrl,
      timeout: client.timeout,
      userAgent: client.userAgent,
      numberKey: client.numberKey,
    ),
    _path,
    post: (headers: _headers, body: body),
    maxBody: _maxReply,
    hasSecret: true,
    tls: tls,
  );
  if (reply.status != HttpStatus.ok) {
    throw _upstream(fn, 'HTTP ${reply.status}');
  }
  final (element, documents) = _read(fn, query.field, reply.text);
  return (element: element, documents: documents, asked: asked);
}

/// The CNPJ or CPF element (receivedInvoice.R3).
String _taxIdXml(String fn, String value) {
  final cnpj = cnpjOf(value);
  // The check digits of an all-zero CNPJ are right, but no company has it.
  if (cnpj != null && !_allZeros.hasMatch(cnpj)) return '<CNPJ>$cnpj</CNPJ>';
  final cpf = cpfOf(value);
  if (cpf != null) return '<CPF>$cpf</CPF>';
  throw badInput(
    fn,
    'taxId',
    'receivedInvoice.R3',
    'taxId is not a valid CNPJ or CPF',
  );
}

/// The `cUFAutor` element, or nothing without a state (receivedInvoice.R3).
String _stateXml(String fn, String? stateCode) {
  if (stateCode == null) return '';
  if (_state.hasMatch(stateCode)) return '<cUFAutor>$stateCode</cUFAutor>';
  throw badArgument(
    fn,
    'stateCode',
    'receivedInvoice.R3',
    'stateCode must be the IBGE code of a state',
  );
}

/// An NSU with its 15 digits (receivedInvoice.R3).
String _nsuOf(String fn, String field, String value) {
  if (_nsu.hasMatch(value)) return value.padLeft(15, '0');
  throw badArgument(
    fn,
    field,
    'receivedInvoice.R3',
    '$field must be text of 1 to 15 digits',
  );
}

/// An NF-e key of model 55 (receivedInvoice.R3).
String _askedKeyOf(String fn, String field, String value) {
  final key = nfeKeyOf(value);
  if (key != null && key.substring(20, 22) == '55') return key;
  throw badInput(
    fn,
    field,
    'receivedInvoice.R3',
    'key is not a valid key of model 55',
  );
}

BrasilInterfaceApiException _upstream(String fn, String what) =>
    BrasilInterfaceApiException(
      ErrorKind.upstream,
      fn,
      '$fn: $what',
      rule: 'receivedInvoice.R6',
    );

BrasilInterfaceApiException _badShape(String fn) =>
    _upstream(fn, 'the reply does not have the expected shape');

/// The answer in a SOAP reply and its documents, or its error
/// (receivedInvoice.R5, R6). [field] is the argument the query is about.
(Element, List<ReceivedDocument>) _read(String fn, String field, String text) {
  final root = parseXml(text, maxTags: 1000); // receivedInvoice.R5
  if (root == null || !root.isNamed(_soap, 'Envelope')) throw _badShape(fn);
  final answer = root
      .at(_soap, ['Body'])
      ?.at(_wsdl, ['nfeDistDFeInteresseResponse', 'nfeDistDFeInteresseResult'])
      ?.at(nfe, ['retDistDFeInt']);
  final status = textAt(answer, ['cStat']);
  if (answer == null || !_status.hasMatch(status)) throw _badShape(fn);
  // A 656 counts whatever else is wrong: the caller must wait.
  if (status == '656') throw _tooMany(fn, field, answer);
  if ([
    'ultNSU',
    'maxNSU',
    'loteDistDFeInt',
  ].any((name) => answer.children(nfe, name).length > 1)) {
    throw _badShape(fn);
  }
  // A list has no "none", and it sends no key, so a 217 there is no answer to
  // it.
  if (status == '137' || (status == '217' && field != 'afterNsu')) {
    return (answer, const []);
  }
  if (status != '138') throw _refusal(fn, field, status);
  final zipped =
      answer.at(nfe, ['loteDistDFeInt'])?.children(nfe, 'docZip') ?? const [];
  if (zipped.isEmpty || zipped.length > (field == 'afterNsu' ? _pageSize : 1)) {
    throw _badShape(fn);
  }
  return (answer, [for (final each in zipped) documentOf(each)]);
}

/// The error of a 656. A caller of [listSince] who lost the position starts
/// again from the one it has (NT 2014.002, 3.11.4.1).
BrasilInterfaceApiException _tooMany(String fn, String field, Element answer) {
  final last = field == 'afterNsu' ? _positionAt(answer, 'ultNSU') : null;
  final known = last == null ? '' : '; the last NSU is $last';
  return BrasilInterfaceApiException(
    ErrorKind.rateLimited,
    fn,
    '$fn: cStat 656: too many queries, wait one hour$known',
    rule: 'receivedInvoice.R6',
    retryAfter: const Duration(hours: 1),
  );
}

/// The error of a `cStat`, in our own words: the server's may quote the request
/// (receivedInvoice.R6). A code about an argument that the function does not
/// have is no answer to it.
BrasilInterfaceApiException _refusal(String fn, String field, String status) {
  const rule = 'receivedInvoice.R6';
  if (_refusedCertificate.hasMatch(status)) {
    return BrasilInterfaceApiException(
      ErrorKind.auth,
      fn,
      '$fn: cStat $status: the certificate was refused',
      rule: rule,
    );
  }
  if (_refusedTaxId.hasMatch(status)) {
    return badInput(fn, 'taxId', rule, 'cStat $status: the taxId was refused');
  }
  if (status == '589' && field != 'key') {
    return badInput(
      fn,
      field,
      rule,
      'cStat $status: the NSU is over the last one',
    );
  }
  if (_refusedKey.hasMatch(status) && field == 'key') {
    return badInput(
      fn,
      field,
      rule,
      'cStat $status: no invoice is given for this key',
    );
  }
  return _upstream(fn, 'cStat $status: the query was refused');
}

/// An NSU of the reply without the XML spaces around it, or null when it is not
/// one (receivedInvoice.R6).
String? _positionAt(Element answer, String name) {
  final nsu = withoutSpacesAround(textAt(answer, [name]));
  return _nsu.hasMatch(nsu) ? nsu : null;
}

/// Compares two NSU as numbers: `7` is `000000000000007`.
bool _isSameNumber(String nsu, String asked) =>
    _digits.hasMatch(nsu) &&
    nsu.replaceFirst(_zerosBefore, '') == asked.replaceFirst(_zerosBefore, '');
