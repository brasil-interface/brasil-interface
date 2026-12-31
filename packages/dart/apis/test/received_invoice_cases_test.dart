// The cases that every language must answer alike.
import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';

import 'received_invoice_certificates.dart';
import 'received_invoice_support.dart';

/// Dart refuses these when it compiles, and its TLS takes a key of 1024 bits.
const Set<String> _cannot = {
  'nullRequest',
  'wrongType',
  'unknownName',
  'anyEnvironment',
  'refusesWeakKey',
};

bool _runs(Fields c) {
  final needs = c['needs'] as List<Object?>? ?? const [];
  final request = c['request'] as Fields? ?? const {};
  // `nsu` and `key` cannot be null.
  final hasNull = [
    'nsu',
    'key',
  ].any((name) => request.containsKey(name) && request[name] == null);
  return !hasNull && !needs.any(_cannot.contains);
}

/// Keeps what a call asks of its HTTP client, and sends nothing.
final class _NoNetwork extends HttpOverrides {
  final List<String> urls = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) => _NoClient(urls);
}

final class _NoClient implements HttpClient {
  new(this.urls);

  final List<String> urls;

  @override
  Future<HttpClientRequest> postUrl(Uri url) {
    urls.add('$url');
    throw const SocketException('nothing is sent');
  }

  @override
  set findProxy(String Function(Uri url)? f) {}

  @override
  void close({bool force = false}) {}

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw StateError('${invocation.memberName}');
}

void main() {
  group('arguments', () {
    for (final c in listOf(cases['arguments']).where(_runs)) {
      test(c['id'], () async {
        final server = await serve({'text': 'empty'});
        final options = optionsFor(
          server.port,
          c['options'] as Fields? ?? const {},
        );
        final expected = c['expect']! as Fields;
        final run = Future.sync(
          () => call(
            requestOf(c['fn']! as String, c['request']! as Fields),
            options,
          ),
        );
        if (expected['error'] case final Fields error) {
          await expectFailure(run, error);
          expect(server.seen, isEmpty);
          return;
        }
        await run;
        final wanted = cases['request']! as Fields;
        final got = server.seen.single;
        expect(
          [got.method, got.path, got.body, got.client],
          [
            wanted['method'],
            wanted['path'],
            (wanted['body']! as String).replaceFirst(
              '{content}',
              expected['sends']! as String,
            ),
            '/CN=$company',
          ],
        );
        for (final MapEntry(:key, :value)
            in (wanted['headers']! as Fields).entries) {
          expect(got.headers.value(key), value);
        }
      });
    }
  });

  group('addresses', () {
    for (final c in listOf(cases['addresses']).where(_runs)) {
      test(c['id'], () async {
        final request = requestOf('listSince', c['request']! as Fields);
        final expected = c['expect']! as Fields;
        final network = _NoNetwork();
        await expectFailure(
          HttpOverrides.runWithHttpOverrides(
            () => call(request, c['options']! as Fields),
            network,
          ),
          expected['error'] as Fields? ?? const {'kind': 'network'},
        );
        expect(network.urls, [?expected['url']]);
      });
    }
  });

  group('replies', () {
    for (final c in listOf(cases['replies'])) {
      for (final MapEntry(key: fn, :value)
          in (c['expect']! as Fields).entries) {
        test('${c['id']} $fn', () async {
          final reply = c['reply']! as Fields;
          final expected = value! as Fields;
          final server = await serve(reply);
          final run = call(
            requestOf(fn, c['request'] as Fields? ?? const {}),
            optionsFor(server.port),
          );
          if (expected['error'] case final Fields error) {
            await expectFailure(run, error);
          } else {
            expect(await run, returnsOf(reply, expected['returns']));
          }
          expect(server.seen, hasLength(1));
        });
      }
    }
  });
}
