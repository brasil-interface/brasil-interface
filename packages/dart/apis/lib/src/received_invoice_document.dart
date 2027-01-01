import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:brasil_interface_apis/src/document_numbers.dart';
import 'package:brasil_interface_apis/src/http.dart' show mebibyte;
import 'package:brasil_interface_apis/src/received_invoice_types.dart';
import 'package:brasil_interface_apis/src/text.dart';
import 'package:brasil_interface_apis/src/xml.dart';

/// The namespace of the reply and of every document. It is a name, and nothing
/// is opened there.
const String nfe = 'http://www.portalfiscal.inf.br/nfe';

const int _maxDocument = mebibyte; // after gzip (receivedInvoice.R4)
const int _maxTags = 150000; // receivedInvoice.R5
// Not `+`: that overflows the stack on some millions of spaces.
final RegExp _xmlSpace = RegExp(r'[ \t\r\n]');
final RegExp _base64 = RegExp(r'^[A-Za-z0-9+/]*={0,2}$');
const _alphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/// By the `cStat` of a protocol: MOC 7.0, Anexo I, 4.4.1 and 4.4.3.
const Map<String, InvoiceStatus> _protocolStatus = {
  '100': InvoiceStatus.authorized,
  '150': InvoiceStatus.authorized,
  '101': InvoiceStatus.cancelled,
  '151': InvoiceStatus.cancelled,
  '110': InvoiceStatus.denied,
  '301': InvoiceStatus.denied,
  '302': InvoiceStatus.denied,
  '303': InvoiceStatus.denied,
};

/// By the `cSitNFe` of a summary: NT 2014.002, 3.11.1.
const Map<String, InvoiceStatus> _summaryStatus = {
  '1': InvoiceStatus.authorized,
  '2': InvoiceStatus.denied,
  '3': InvoiceStatus.cancelled,
};

/// The document of a `docZip`. One that cannot be read is `unreadable`, and no
/// error (receivedInvoice.R8).
ReceivedDocument documentOf(Element zipped) {
  final xml = _unzipped(zipped.text);
  final root = xml == null ? null : parseXml(xml, maxTags: _maxTags);
  final (type, key, invoice, event) = _contentOf(root);
  return ReceivedDocument(
    nsu: zipped.attribute('NSU'),
    schema: zipped.attribute('schema'),
    type: type,
    xml: xml,
    key: hasKeyShape(key) ? key : null,
    invoice: invoice,
    event: event,
  );
}

/// The text at a path of NF-e elements, or empty when it is absent or comes
/// twice.
String textAt(Element? start, List<String> path) =>
    start?.at(nfe, path)?.text ?? '';

/// The type, key and fields of a document. Each path is in the rules, under
/// "Fields".
(DocumentType, String, InvoiceSummary?, EventSummary?) _contentOf(
  Element? root,
) {
  if (root == null) return (DocumentType.unreadable, '', null, null);
  if (root.isNamed(nfe, 'nfeProc')) {
    final info = root.at(nfe, ['NFe', 'infNFe']);
    final id = info?.attribute('Id') ?? '';
    return (
      DocumentType.invoice,
      id.startsWith('NFe') ? id.substring(3) : '',
      _invoiceOf(
        info?.at(nfe, ['emit']),
        issuedAt: textAt(info, ['ide', 'dhEmi']),
        total: textAt(info, ['total', 'ICMSTot', 'vNF']),
        status: _protocolStatus[textAt(root, ['protNFe', 'infProt', 'cStat'])],
      ),
      null,
    );
  }
  if (root.isNamed(nfe, 'resNFe')) {
    return (
      DocumentType.invoiceSummary,
      textAt(root, ['chNFe']),
      _invoiceOf(
        root,
        issuedAt: textAt(root, ['dhEmi']),
        total: textAt(root, ['vNF']),
        status: _summaryStatus[textAt(root, ['cSitNFe'])],
      ),
      null,
    );
  }
  if (root.isNamed(nfe, 'procEventoNFe')) {
    final info = root.at(nfe, ['evento', 'infEvento']);
    return (
      DocumentType.event,
      textAt(info, ['chNFe']),
      null,
      _eventOf(
        info,
        description: textAt(info, ['detEvento', 'descEvento']),
        // The protocol of the event itself: detEvento may have the one of the
        // invoice.
        protocol: textAt(root, ['retEvento', 'infEvento', 'nProt']),
      ),
    );
  }
  if (root.isNamed(nfe, 'resEvento')) {
    return (
      DocumentType.eventSummary,
      textAt(root, ['chNFe']),
      null,
      _eventOf(
        root,
        description: textAt(root, ['xEvento']),
        protocol: textAt(root, ['nProt']),
      ),
    );
  }
  return (DocumentType.other, '', null, null);
}

/// The fields of an invoice, or null when one has no value
/// (receivedInvoice.R9).
InvoiceSummary? _invoiceOf(
  Element? issuer, {
  required String issuedAt,
  required String total,
  required InvoiceStatus? status,
}) {
  // A layout has one of the two, so both is a field that comes twice.
  final taxIds = [
    ...?issuer?.children(nfe, 'CNPJ'),
    ...?issuer?.children(nfe, 'CPF'),
  ];
  final taxId = taxIds.length == 1 ? taxIds.single.text : '';
  final name = textAt(issuer, ['xNome']);
  if ([taxId, name, issuedAt, total].contains('')) return null;
  return InvoiceSummary(
    issuerTaxId: taxId,
    issuerName: name,
    issuedAt: issuedAt,
    total: total,
    status: status,
  );
}

/// The fields of an event, or null when one has no value (receivedInvoice.R9).
EventSummary? _eventOf(
  Element? info, {
  required String description,
  required String protocol,
}) {
  final code = textAt(info, ['tpEvento']);
  final sequence = textAt(info, ['nSeqEvento']);
  final at = textAt(info, ['dhEvento']);
  if ([code, sequence, description, at, protocol].contains('')) return null;
  return EventSummary(
    code: code,
    sequence: sequence,
    description: description,
    occurredAt: at,
    protocol: protocol,
  );
}

/// The text of a `docZip`, or null for bad base64, gzip or UTF-8, or a text
/// over the limit.
String? _unzipped(String content) {
  final packed = content.replaceAll(_xmlSpace, '');
  // The decoder of the SDK also takes the URL alphabet and a `%3D`.
  if (!_base64.hasMatch(packed)) return null;
  final Uint8List zipped;
  try {
    zipped = base64.decode(_withoutLeftover(packed));
  } on FormatException {
    return null;
  }
  final bytes = _inflated(zipped);
  return bytes == null ? null : utf8TextOf(bytes);
}

/// [packed] with no bits left over before its `=`: the decoder refuses them,
/// and they do not matter (receivedInvoice.R8).
String _withoutLeftover(String packed) {
  final end = packed.indexOf('=');
  if (end < 1) return packed;
  final used = packed.endsWith('==') ? 0x30 : 0x3c;
  final last = _alphabet[_alphabet.indexOf(packed[end - 1]) & used];
  return packed.replaceRange(end - 1, end, last);
}

/// A gzip member that goes after the ones of a document. The decoder of the SDK
/// says nothing about a gzip that is cut: then this one is not read as itself,
/// and does not end the text.
final Uint8List _mark = utf8.encode('the end of the gzip');
final List<int> _markZipped = gzip.encode(_mark);

/// The bytes of a gzip, or null when it is bad, cut, or over the limit. The
/// decoder reads members in a row as one, and refuses other bytes after them.
Uint8List? _inflated(Uint8List zipped) {
  // It would read the zlib format too.
  if (zipped.length < 2 || zipped[0] != 0x1f || zipped[1] != 0x8b) return null;
  final out = _Limited(_maxDocument + _mark.length);
  try {
    final filter = RawZLibFilter.inflateFilter(gzip: true);
    for (final part in [zipped, _markZipped]) {
      // One byte at a time: after an empty member, the decoder of the SDK does
      // not read the rest of what it was given.
      for (var i = 0; i < part.length; i++) {
        filter.process(part, i, i + 1);
        _drain(filter, out);
      }
    }
    _drain(filter, out, end: true);
  } on FormatException {
    return null;
  }
  final bytes = out.bytes.takeBytes();
  final size = bytes.length - _mark.length;
  if (size < 0) return null;
  for (var i = 0; i < _mark.length; i++) {
    if (bytes[size + i] != _mark[i]) return null;
  }
  return Uint8List.sublistView(bytes, 0, size);
}

/// Moves to [out] what [filter] has ready.
void _drain(RawZLibFilter filter, _Limited out, {bool end = false}) {
  while (true) {
    final chunk = filter.processed(flush: false, end: end);
    if (chunk == null || chunk.isEmpty) return;
    out.add(chunk);
  }
}

/// Keeps at most [limit] bytes, and stops the decoder at the next one, before a
/// gzip bomb fills the memory.
final class _Limited {
  new(this.limit);

  final int limit;
  final BytesBuilder bytes = BytesBuilder(copy: false);

  void add(List<int> chunk) {
    bytes.add(chunk);
    if (bytes.length > limit) throw const FormatException('too big');
  }
}
