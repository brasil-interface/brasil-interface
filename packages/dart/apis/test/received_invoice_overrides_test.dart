// The received invoices do not use the HttpOverrides of the program:
// one that takes every certificate is common, and it would let anyone read
// them. In a file of its own, because the overrides are global.
import 'dart:io';

import 'package:test/test.dart';

import 'received_invoice_certificates.dart';
import 'received_invoice_support.dart';

/// Changes each client of the program.
final class _Changed extends HttpOverrides {
  new(this.change);

  final void Function(HttpClient client) change;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    change(client);
    return client;
  }
}

void main() {
  final takesAll = _Changed(
    (client) => client.badCertificateCallback = (_, _, _) => true,
  );
  final connects = _Changed(
    (client) => client.connectionFactory = (url, _, _) =>
        SecureSocket.startConnect(
          url.host,
          url.port,
          onBadCertificate: (_) => true,
        ),
  );
  tearDown(() => HttpOverrides.global = null);

  test('a server that is not trusted gets no request', () async {
    final other = Issued('Another CA', EcKey());
    final own = Issued(
      '127.0.0.1',
      EcKey(),
      issuer: other,
      host: const [127, 0, 0, 1],
    );
    for (final overrides in [takesAll, connects]) {
      HttpOverrides.global = overrides;
      final server = await serveRaw((socket) => socket.destroy(), own: own);
      await expectFailure(
        call(requestOf('listSince'), optionsFor(server.port)),
        const {'kind': 'network', 'rule': 'C-ERR-2', 'field': null},
      );
      expect(server.requests(), 0);
    }
  });
}
