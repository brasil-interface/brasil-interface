// Asks a fake server from a process of its own: received_invoice_test.dart
// starts it with another environment, or other roots of the platform. The
// first line of its input says what to ask; it prints how it ended.
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/received_invoice.dart';

/// Takes each request to a port of this computer, whatever its address.
final class _ToPort extends HttpOverrides {
  new(this.port);

  final int port;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..connectionFactory = (url, proxyHost, proxyPort) async {
          final host = proxyHost ?? url.host;
          final socket = await Socket.connect(
            InternetAddress.loopbackIPv4,
            port,
          );
          return ConnectionTask.fromSocket(
            SecureSocket.secure(socket, host: host, context: context),
            socket.destroy,
          );
        };
}

Future<void> main() async {
  final given = jsonDecode(stdin.readLineSync()!) as Map<String, Object?>;
  Future<void> ask() => listSince(
    ListSinceRequest(
      certificatePem: given['certificatePem']! as String,
      privateKeyPem: given['privateKeyPem']! as String,
      taxId: given['taxId']! as String,
    ),
    baseUrl: given['baseUrl'] as String?,
    serverCaPem: given['serverCaPem'] as String?,
  );
  try {
    await switch (given['port']) {
      final int port => HttpOverrides.runWithHttpOverrides(ask, _ToPort(port)),
      _ => ask(),
    };
    stdout.write('done');
  } on BrasilInterfaceApiException catch (error) {
    stdout.write(error.kind.name);
  }
}
