// The gov.br login does not use the HttpOverrides of the program: one that
// takes every certificate is common, and it would let anyone read the client
// secret. In a file of its own, because the overrides are global.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/govbr.dart' as govbr;
import 'package:brasil_interface_apis/src/errors.dart';
import 'package:brasil_interface_apis/src/http.dart';
import 'package:test/test.dart';

import 'govbr_support.dart' as login;
import 'http_support.dart' show failure;
import 'received_invoice_certificates.dart' show EcKey, Issued;

/// Takes every certificate, in each client of the program.
final class _TakesAll extends HttpOverrides {
  int made = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    made++;
    return super.createHttpClient(context)
      ..badCertificateCallback = (_, _, _) => true;
  }
}

/// A server whose certificate nobody trusts. Gives its address, and the count
/// of its requests.
Future<(String, int Function())> _untrusted() async {
  final own = Issued('127.0.0.1', EcKey(), host: const [127, 0, 0, 1]);
  final context = SecurityContext()
    ..useCertificateChainBytes(utf8.encode(own.pem))
    ..usePrivateKeyBytes(utf8.encode(own.key.pem));
  final server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    context,
  );
  addTearDown(() => server.close(force: true));
  var requests = 0;
  server.listen((request) {
    requests++;
    unawaited(request.response.close());
  }, onError: (Object _) {});
  return ('https://127.0.0.1:${server.port}/', () => requests);
}

void main() {
  late _TakesAll takesAll;
  setUp(() => HttpOverrides.global = takesAll = _TakesAll());
  tearDown(() => HttpOverrides.global = null);

  test(
    'a request with a secret checks the certificate of the server',
    () async {
      final (address, requests) = await _untrusted();
      final client = clientOf(
        'exchangeCode',
        address,
        timeout: const Duration(seconds: 10),
      );
      final error = await failure(request(client, '/token', hasSecret: true));
      expect(error.kind, ErrorKind.network);
      expect((requests(), takesAll.made), (0, 0));
      // The same server takes a request of a client that uses the overrides.
      await request(client, '/token');
      expect((requests(), takesAll.made), (1, 1));
    },
  );

  test('no request of the login uses the overrides', () async {
    final server = await login.FakeGovbr.start();
    final key = login.newKey(2048);
    server
      ..jwk = login.answer(
        jsonEncode({
          'keys': [key.jwk],
        }),
      )
      ..give(login.signed(login.claims(server.issuer), key));
    final session = await govbr.exchangeCode(login.exchange(server.issuer));
    expect(session.sub, login.idClaim);
    expect((server.requests.length, takesAll.made), (2, 0));
  });
}
