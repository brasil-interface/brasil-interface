// The shared cases of receivedInvoice, and the fake server that answers them.
// How to read the cases is in `about`, at the top of their file.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/received_invoice.dart';
import 'package:test/test.dart';

import 'received_invoice_certificates.dart';

/// A JSON object.
typedef Fields = Map<String, Object?>;

/// The shared cases.
final Fields cases = jsonDecode(
  File('../../../spec/domains/receivedInvoice/cases.json').readAsStringSync(),
) as Fields;

/// The certificates of this run.
final Authority invented = Authority();

final Map<String, String> _pems = {
  ...invented.pems,
  ...(cases['pemTexts']! as Fields).cast<String, String>(),
};

/// The cases of a list.
List<Fields> listOf(Object? value) =>
    (value as List<Object?>? ?? const []).cast<Fields>();

/// A field as text, with the PEM in the place of its names. A null or absent
/// one is null.
String? textOf(Object? value) => switch (value) {
  {'pem': final List<Object?> names} =>
    names.map((name) => _pems[name]!).join(),
  _ => value as String?,
};

Environment? _environmentOf(Object? value) => switch (value) {
  'test' => Environment.test,
  'production' => Environment.production,
  // Another text cannot be passed: it is left out.
  _ => null,
};

/// The request of [fn] with [change].
ReceivedInvoiceRequest requestOf(String fn, [Fields change = const {}]) {
  final base = cases['base']! as Fields;
  final given = {
    ...base['request']! as Fields,
    ...base[fn]! as Fields,
    ...change,
  };
  final certificatePem = textOf(given['certificatePem'])!;
  final privateKeyPem = textOf(given['privateKeyPem'])!;
  final taxId = given['taxId']! as String;
  final environment = _environmentOf(given['environment']);
  final stateCode = given['stateCode'] as String?;
  return switch (fn) {
    'listSince' => ListSinceRequest(
      certificatePem: certificatePem,
      privateKeyPem: privateKeyPem,
      taxId: taxId,
      afterNsu: given['afterNsu'] as String?,
      environment: environment,
      stateCode: stateCode,
    ),
    'getByNsu' => GetByNsuRequest(
      certificatePem: certificatePem,
      privateKeyPem: privateKeyPem,
      taxId: taxId,
      nsu: given['nsu']! as String,
      environment: environment,
      stateCode: stateCode,
    ),
    _ => GetByKeyRequest(
      certificatePem: certificatePem,
      privateKeyPem: privateKeyPem,
      taxId: taxId,
      key: given['key']! as String,
      environment: environment,
      stateCode: stateCode,
    ),
  };
}

/// Calls the function of [request], and gives the result as JSON.
Future<Object?> call(ReceivedInvoiceRequest request, Fields options) async {
  final baseUrl = textOf(options['baseUrl']);
  final serverCaPem = textOf(options['serverCaPem']);
  final seconds = options['timeout'] as num? ?? 10;
  final timeout = Duration(milliseconds: (seconds * 1000).round());
  switch (request) {
    case ListSinceRequest():
      final page = await listSince(
        request,
        baseUrl: baseUrl,
        serverCaPem: serverCaPem,
        timeout: timeout,
      );
      return {
        'documents': page.documents.map(_document).toList(),
        'lastNsu': page.lastNsu,
        'maxNsu': page.maxNsu,
        'hasMore': page.hasMore,
      };
    case GetByNsuRequest():
      return _document(
        await getByNsu(
          request,
          baseUrl: baseUrl,
          serverCaPem: serverCaPem,
          timeout: timeout,
        ),
      );
    case GetByKeyRequest():
      return _document(
        await getByKey(
          request,
          baseUrl: baseUrl,
          serverCaPem: serverCaPem,
          timeout: timeout,
        ),
      );
  }
}

Fields? _document(ReceivedDocument? document) {
  if (document == null) return null;
  final invoice = document.invoice;
  final event = document.event;
  return {
    'nsu': document.nsu,
    'schema': document.schema,
    'type': document.type.name,
    'xml': document.xml,
    'key': document.key,
    'invoice': invoice == null
        ? null
        : {
            'issuerTaxId': invoice.issuerTaxId,
            'issuerName': invoice.issuerName,
            'issuedAt': invoice.issuedAt,
            'total': invoice.total,
            'status': invoice.status?.name,
          },
    'event': event == null
        ? null
        : {
            'code': event.code,
            'sequence': event.sequence,
            'description': event.description,
            'occurredAt': event.occurredAt,
            'protocol': event.protocol,
          },
  };
}

/// The text of a recipe.
String textMade(Fields recipe) {
  final texts = cases['texts']! as Fields;
  var text = texts[recipe['text']] as String? ?? recipe['text']! as String;
  for (final change in recipe['replace'] as List<Object?>? ?? const []) {
    final [from, to] = (change! as List<Object?>).cast<String>();
    if (!text.contains(from)) throw StateError('the text has no $from');
    text = text.replaceFirst(from, to);
  }
  if (recipe['fill'] case [
    final String mark,
    final String part,
    final int times,
  ]) {
    text = text.replaceFirst(mark, part * times);
  }
  final missing = (recipe['padTo'] as int? ?? 0) - utf8.encode(text).length;
  return missing > 0 ? text + ' ' * missing : text;
}

/// A text as the content of a `docZip`.
String zippedOf(String text) => base64.encode(gzip.encode(utf8.encode(text)));

String _attribute(Fields document, String name, String key, String byDefault) {
  final value = document.containsKey(key) ? document[key] : byDefault;
  return value == null ? '' : ' $name="$value"';
}

/// The body of a reply of the cases.
String bodyOf(Fields reply) {
  final documents = listOf(reply['documents']).map((each) {
    final nsu = _attribute(each, 'NSU', 'nsu', '000000000000007');
    final schema = _attribute(each, 'schema', 'schema', 'x_v1.01.xsd');
    final content = each['content'] ?? zippedOf(textMade(each));
    return '<docZip$nsu$schema>$content</docZip>';
  });
  return textMade(reply).replaceAll('{documents}', documents.join());
}

/// What a call must give, with the text of each document in the place of
/// `sent`.
Object? returnsOf(Fields reply, Object? wanted) {
  if (wanted is! Fields) return wanted;
  final sent = listOf(reply['documents']);
  Fields filled(Fields document, int at) => {
    ...document,
    if (document['xml'] == 'sent') 'xml': textMade(sent[at]),
  };
  if (!wanted.containsKey('documents')) return filled(wanted, 0);
  return {
    ...wanted,
    'documents': [
      for (final (at, each) in listOf(wanted['documents']).indexed)
        filled(each, at),
    ],
  };
}

/// A request that the fake server got.
typedef Seen = ({
  String method,
  String path,
  HttpHeaders headers,
  String body,
  String? client,
});

/// The TLS of a server with the certificate [own], which takes clients of the
/// invented company root.
SecurityContext serverTls([Issued? own]) {
  final certificate = own ?? invented.server;
  final root = utf8.encode(invented.root.pem);
  return SecurityContext()
    ..useCertificateChainBytes(utf8.encode(certificate.pem))
    ..usePrivateKeyBytes(utf8.encode(certificate.key.pem))
    ..setTrustedCertificatesBytes(root)
    ..setClientAuthoritiesBytes(root);
}

/// The options to ask a server on [port].
Fields optionsFor(int port, [Fields change = const {}]) => {
  'baseUrl': 'https://127.0.0.1:$port/',
  ...(cases['base']! as Fields)['options']! as Fields,
  ...change,
};

/// An invented tax authority on this computer. It gives [reply], a reply of the
/// cases, to every request.
Future<({int port, List<Seen> seen})> serve(Fields reply) async {
  final body = utf8.encode(bodyOf(reply));
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    serverTls(),
    requestClientCertificate: true,
  );
  addTearDown(() => server.close(force: true));
  final seen = <Seen>[];
  server.listen((request) async {
    seen.add((
      method: request.method,
      path: '${request.uri}',
      headers: request.headers,
      body: await utf8.decodeStream(request),
      client: request.certificate?.subject,
    ));
    final response = request.response
      ..statusCode = reply['status'] as int? ?? 200;
    (reply['headers'] as Fields? ?? const {}).forEach(
      (name, value) => response.headers.set(name, value!),
    );
    response.add(body);
    await response.close();
  });
  return (port: server.port, seen: seen);
}

/// A server that speaks no HTTP of its own: [answer] writes to each connection
/// that sent something. `requests` counts them.
Future<({int port, int Function() requests})> serveRaw(
  FutureOr<void> Function(SecureSocket socket) answer, {
  Issued? own,
}) async {
  final server = await SecureServerSocket.bind(
    InternetAddress.loopbackIPv4,
    0,
    serverTls(own),
    requestClientCertificate: true,
  );
  addTearDown(server.close);
  var count = 0;
  server.listen(
    (socket) {
      var isFirst = true;
      unawaited(socket.done.then<void>((_) {}, onError: (_) {}));
      socket.listen((_) {
        if (!isFirst) return;
        isFirst = false;
        count++;
        unawaited(Future.sync(() => answer(socket)));
      }, onError: (_) {});
    },
    onError: (_) {}, // a client that refuses the certificate
  );
  return (port: server.port, requests: () => count);
}

/// The texts no error shows: those of the cases, and a line of each key and
/// certificate.
final List<String> secrets = [
  ...(cases['secrets']! as List<Object?>).cast<String>(),
  for (final name in ['companyKey', 'strangerKey', 'company'])
    invented.pems[name]!.split('\n')[1],
];

/// Fails when [shown] has a secret (receivedInvoice.R10).
void expectNoSecret(String shown) =>
    expect(secrets.where(shown.contains), isEmpty);

/// Runs [run], which must fail as [wanted], an error of the cases.
Future<void> expectFailure(Future<Object?> run, Fields wanted) async {
  final BrasilInterfaceApiException error;
  try {
    await run;
    fail('the call did not fail');
  } on BrasilInterfaceApiException catch (e) {
    error = e;
  }
  final kind = error.kind.name.replaceAllMapped(
    RegExp('[A-Z]'),
    (m) => '_${m[0]!.toLowerCase()}',
  );
  expect(
    [kind, error.field, if (wanted.containsKey('rule')) error.rule],
    [
      wanted['kind'],
      wanted['field'],
      if (wanted.containsKey('rule')) wanted['rule'],
    ],
  );
  if (wanted['retryAfter'] case final int seconds) {
    expect(error.retryAfter, Duration(seconds: seconds));
  }
  for (final text in wanted['says'] as List<Object?>? ?? const []) {
    expect(error.message, contains(text));
  }
  for (final text in wanted['saysNot'] as List<Object?>? ?? const []) {
    expect(error.message, isNot(contains(text)));
  }
  expectNoSecret('$error ${error.message} ${error.field} ${error.rule}');
}
