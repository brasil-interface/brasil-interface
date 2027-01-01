// What each language tests on its own: the wire, the TLS, the certificate and
// the key, hostile documents, and what is not shown or written.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:brasil_interface_apis/received_invoice.dart';
import 'package:brasil_interface_apis/src/received_invoice_document.dart';
import 'package:brasil_interface_apis/src/xml.dart';
import 'package:test/test.dart';

import 'received_invoice_certificates.dart';
import 'received_invoice_support.dart';

const Fields _network = {'kind': 'network', 'rule': 'C-ERR-2', 'field': null};
const Fields _upstream = {'kind': 'upstream', 'rule': 'C-ERR-2', 'field': null};
const Fields _timeout = {'kind': 'timeout', 'rule': 'C-ERR-2', 'field': null};
const int _mebibyte = 1 << 20;

Fields _refused(String field, [String kind = 'invalid_argument']) => {
  'kind': kind,
  'rule': field == 'taxId' ? 'receivedInvoice.R3' : 'receivedInvoice.R2',
  'field': field,
};

Future<Object?> _list(int port, [Fields change = const {}]) =>
    call(requestOf('listSince', change), optionsFor(port));

Element? _parse(String text) => parseXml(text, maxTags: 150000);

/// The document of a `docZip` with these bytes.
ReceivedDocument _unzipped(List<int> bytes) =>
    documentOf(_parse('<docZip>${base64.encode(bytes)}</docZip>')!);

List<int> _gzipped(String text) => gzip.encode(utf8.encode(text));

/// How received_invoice_child.dart ends.
Future<({String out, String err})> _child(
  Fields given, {
  List<String> flags = const [],
  Map<String, String> environment = const {},
}) async {
  final process = await Process.start(Platform.resolvedExecutable, [
    ...flags,
    'test/received_invoice_child.dart',
  ], environment: environment);
  process.stdin.writeln(
    jsonEncode({
      'certificatePem': invented.client.pem + invented.middle.pem,
      'privateKeyPem': invented.client.key.pem,
      'taxId': '12ABC34501DE35',
      ...given,
    }),
  );
  final (out, err, _) = await (
    process.stdout.transform(utf8.decoder).join(),
    process.stderr.transform(utf8.decoder).join(),
    process.exitCode,
  ).wait;
  return (out: out, err: err);
}

void main() {
  group('the wire', () {
    test('a server of another root or host gets no request', () async {
      final other = Issued('Another CA', EcKey());
      const here = [127, 0, 0, 1];
      const there = [127, 0, 0, 2];
      for (final own in [
        Issued('127.0.0.1', EcKey(), issuer: other, host: here),
        Issued('127.0.0.1', EcKey(), issuer: invented.serverRoot, host: there),
      ]) {
        final server = await serveRaw((_) {}, own: own);
        await expectFailure(_list(server.port), _network);
        expect(server.requests(), 0);
      }
    });

    test('a broken reply is one request, and says nothing', () async {
      final body = utf8.encode(bodyOf(const {'text': 'empty'}));
      for (final (bytes, wanted) in [
        (const <int>[], _network),
        ([...ascii.encode('content-length: 99999\r\n\r\n'), ...body], _network),
        ([...ascii.encode('\r\n'), ...body, 0xff], _upstream),
      ]) {
        final server = await serveRaw((socket) async {
          if (bytes.isNotEmpty) {
            socket
              ..write('HTTP/1.1 200 OK\r\n')
              ..add(bytes);
          }
          await socket.close();
          socket.destroy();
        });
        await expectFailure(_list(server.port), wanted);
        expect(server.requests(), 1);
      }
    });

    // The SDK follows this one, and no other, for a POST.
    test('a 303 is not followed', () async {
      final server = await serve(const {
        'text': 'empty',
        'status': 303,
        'headers': {'location': '/other'},
      });
      await expectFailure(_list(server.port), const {
        'kind': 'upstream',
        'rule': 'receivedInvoice.R6',
        'field': null,
      });
      expect(server.seen, hasLength(1));
    });

    test('a reply with no end is read up to 16 MiB', () async {
      var sent = 0;
      var isOpen = true;
      final server = await serveRaw((socket) async {
        socket.write('HTTP/1.1 200 OK\r\n\r\n');
        unawaited(
          socket.done.then<void>(
            (_) => isOpen = false,
            onError: (_) => isOpen = false,
          ),
        );
        while (isOpen && sent < 64) {
          socket.add(List.filled(_mebibyte, 0x20));
          sent++;
          await socket.flush().catchError((_) => isOpen = false);
        }
      });
      await expectFailure(_list(server.port), _upstream);
      // What the sockets hold comes on top of the 16.
      expect(sent, inInclusiveRange(16, 32));
    });

    test('the time limit is for the whole reply', () async {
      for (final head in [
        '',
        'HTTP/1.1 200 OK\r\ncontent-length: 999\r\n\r\n',
      ]) {
        late final Timer timer;
        final server = await serveRaw((socket) {
          socket.write(head);
          timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
            if (head.isNotEmpty) socket.write(' ');
          });
        });
        final watch = Stopwatch()..start();
        await expectFailure(
          call(
            requestOf('listSince'),
            optionsFor(server.port, const {'timeout': 1}),
          ),
          _timeout,
        );
        timer.cancel();
        expect(watch.elapsed, lessThan(const Duration(seconds: 4)));
        expect(server.requests(), 1);
      }
    });

    test('the client options are used', () async {
      final server = await serve(const {'text': 'empty'});
      await listSince(
        requestOf('listSince') as ListSinceRequest,
        baseUrl: 'https://127.0.0.1:${server.port}/',
        serverCaPem: invented.serverRoot.pem,
        userAgent: 'invented',
      );
      final headers = server.seen.single.headers;
      expect(headers.value('user-agent'), 'invented');
      expect(headers.value('accept'), 'text/xml');
    });

    test('the real address trusts the roots of the platform, and checks the '
        'name', () async {
      final folder = Directory.systemTemp.createTempSync();
      addTearDown(() => folder.deleteSync(recursive: true));
      final root = File('${folder.path}/root.pem')
        ..writeAsStringSync(invented.serverRoot.pem);
      const right = 'www1.nfe.fazenda.gov.br';
      for (final (host, flags, wanted) in [
        (right, ['--root-certs-file=${root.path}'], 'done'),
        (right, <String>[], 'network'),
        ('evil.example', ['--root-certs-file=${root.path}'], 'network'),
      ]) {
        final server = await serveRaw((socket) async {
          final body = bodyOf(const {'text': 'empty'});
          socket.write('HTTP/1.1 200 OK\r\nconnection: close\r\n\r\n$body');
          await socket.close();
        }, own: Issued(host, EcKey(), issuer: invented.serverRoot, host: host));
        final child = await _child({'port': server.port}, flags: flags);
        expect(child, (out: wanted, err: ''));
        expect(server.requests(), wanted == 'done' ? 1 : 0);
      }
    });

    test('a fake server is not trusted by a root of the platform', () async {
      final folder = Directory.systemTemp.createTempSync();
      addTearDown(() => folder.deleteSync(recursive: true));
      final root = File('${folder.path}/root.pem')
        ..writeAsStringSync(invented.serverRoot.pem);
      final server = await serve(const {'text': 'empty'});
      final child = await _child(
        {
          'baseUrl': 'https://127.0.0.1:${server.port}/',
          'serverCaPem': invented.root.pem,
        },
        flags: ['--root-certs-file=${root.path}'],
      );
      expect(child, (out: 'network', err: ''));
      expect(server.seen, isEmpty);
    });
  });

  group('the certificate and the key', () {
    test('a key has one of three formats', () async {
      final rsa = Issued(company, RsaKey(2048), issuer: invented.middle);
      final own = invented.client;
      for (final (certificate, key) in [
        (own.pem, own.key.oldPem),
        (rsa.pem, rsa.key.oldPem),
        (rsa.pem, rsa.key.pem),
      ]) {
        final server = await serve(const {'text': 'empty'});
        await _list(server.port, {
          'certificatePem': certificate + invented.middle.pem,
          'privateKeyPem': key,
        });
        expect(server.seen.single.client, '/CN=$company');
      }
    });

    test('a block that the reader would skip is refused', () async {
      final own = invented.client.pem;
      final middle = invented.middle.pem;
      for (final text in [
        own.trimRight() + middle,
        '${own}x$middle',
        '$own-----BEGIN CERTIFICATE-----\n$middle',
        '$own-----BEGIN X-----\n$middle',
        own + middle.replaceFirst('-----END ', '-----END X'),
        own + middle.replaceFirst('\n', '\n*'),
      ]) {
        await expectFailure(
          _list(1, {'certificatePem': text}),
          _refused('certificatePem'),
        );
      }
      final key = invented.client.key.pem;
      await expectFailure(
        _list(1, {'privateKeyPem': '${invented.middle.pem.trimRight()}$key'}),
        _refused('privateKeyPem'),
      );
    });

    // The SDK would give the error of the key to the next RSA certificate.
    test('a bad key does not spoil the next call', () async {
      final rsa = Issued(company, RsaKey(2048), issuer: invented.middle);
      for (final text in [
        'no key',
        invented.client.pem,
        // An empty password is still one.
        invented.client.key.encryptedPem(''),
        for (final after in ['', '\r', '\x00', '\x1b', '\u00a0', 'ç'])
          invented.client.key.oldPemWithEmptyPassword(after),
        invented.client.key.oldPem.replaceFirst(
          '\n',
          '\nProc-Type: 4,ENCRYPTED\n\n',
        ),
        pemOf('PRIVATE KEY', randomBytes(64)),
        pemOf('RSA PRIVATE KEY', randomBytes(64)),
      ]) {
        // In its turn: before the tax id (receivedInvoice.R3).
        final run = expectFailure(
          _list(1, {'privateKeyPem': text, 'taxId': 'bad'}),
          _refused('privateKeyPem'),
        );
        // Before any await: the next one may be on another thread, which has
        // other errors.
        SecurityContext().useCertificateChainBytes(utf8.encode(rsa.pem));
        await run;
      }
      // Nor does the error of a caller spoil this one.
      final server = await serve(const {'text': 'empty'});
      expect(
        () => SecurityContext().usePrivateKeyBytes(const []),
        throwsArgumentError,
      );
      await _list(server.port, {
        'certificatePem': rsa.pem + invented.middle.pem,
        'privateKeyPem': rsa.key.pem,
      });
      expect(server.seen, hasLength(1));
    });

    test('a certificate damaged at any byte is a bad argument', () async {
      var count = 0;
      for (var at = 0; at < invented.client.der.length; at++) {
        try {
          await _list(1, {'certificatePem': invented.client.damaged(at)});
        } on BrasilInterfaceApiException catch (error) {
          // The signature is not checked here: then nothing answers on port 1.
          if (error.kind == ErrorKind.network) continue;
          expect(error.kind, ErrorKind.invalidArgument);
          expect(error.field, anyOf('certificatePem', 'privateKeyPem'));
          count++;
        }
      }
      expect(count, greaterThan(50));
    });

    // BoringSSL takes no P-224 for TLS, and reads the certificate.
    test('a certificate that the TLS refuses comes last', () async {
      final other = Issued(company, EcKey(isP224: true));
      final change = {
        'certificatePem': other.pem,
        'privateKeyPem': other.key.pem,
      };
      await expectFailure(
        _list(1, {...change, 'taxId': 'bad'}),
        _refused('taxId', 'invalid_input'),
      );
      await expectFailure(_list(1, change), _refused('certificatePem'));
    });
  });

  group('the numbers', () {
    test('a value of over 256 characters is refused', () async {
      final server = await serve(const {'text': 'empty'});
      const taxId = '12ABC34501DE35';
      await _list(server.port, {'taxId': taxId.padRight(256)});
      await expectFailure(
        _list(server.port, {'taxId': taxId.padRight(257)}),
        _refused('taxId', 'invalid_input'),
      );
    });

    test('only ASCII letters are letters', () async {
      // U+0131 is `I` in capitals, and 12ABC3450IDE has a valid pair of digits.
      for (var digits = 0; digits < 100; digits++) {
        final end = '$digits'.padLeft(2, '0');
        await expectFailure(
          _list(1, {'taxId': '12ABC3450\u0131DE$end'}),
          _refused('taxId', 'invalid_input'),
        );
      }
    });
  });

  group('hostile documents', () {
    const unreadable = DocumentType.unreadable;

    test('a gzip that is cut or has more after it is unreadable', () {
      final whole = _gzipped('<a/>');
      expect(_unzipped(whole).type, DocumentType.other);
      // Each way to pack: a decoder that waits for more may say nothing.
      final long = utf8.encode('<a>${base64.encode(randomBytes(150))}</a>');
      for (final packed in [
        whole,
        gzip.encode(long),
        GZipCodec(level: 0).encode(long),
      ]) {
        for (var size = 0; size < packed.length; size++) {
          final cut = packed.sublist(0, size);
          expect(_unzipped(cut).xml, isNull, reason: '$size');
        }
      }
      for (final after in [
        [0],
        [0x1f],
        [0x1f, 0x8b],
        whole.sublist(0, 10),
        whole.sublist(0, 14),
      ]) {
        expect(_unzipped([...whole, ...after]).xml, isNull, reason: '$after');
      }
      expect(_unzipped(zlib.encode(utf8.encode('<a/>'))).xml, isNull);
    });

    test('empty gzip members around a long document change nothing', () {
      final text = '<a>${base64.encode(randomBytes(300000))}</a>';
      final whole = _gzipped(text);
      final empty = _gzipped('');
      final many = [for (var i = 0; i < 7000; i++) ...empty];
      for (final packed in [
        [...empty, ...whole],
        [...whole, ...empty],
        [...many, ...whole, ...many],
      ]) {
        expect(_unzipped(packed).xml == text, isTrue);
        expect(_unzipped([...packed, 0]).xml, isNull);
      }
    });

    test('an empty document is unreadable', () {
      final document = _unzipped(_gzipped(''));
      expect((document.xml, document.type), ('', unreadable));
    });

    test('a gzip of 512 MiB is read up to the limit', () {
      final member = _gzipped(' ' * _mebibyte);
      final bomb = [for (var i = 0; i < 512; i++) ...member];
      final before = ProcessInfo.currentRss;
      final watch = Stopwatch()..start();
      expect(_unzipped(bomb).xml, isNull);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(ProcessInfo.currentRss - before, lessThan(128 * _mebibyte));
    });

    test('hostile XML takes neither the stack nor the time', () {
      const size = _mebibyte;
      String many(String part, [int? of]) =>
          part * ((of ?? size) ~/ part.length);
      final watch = Stopwatch()..start();
      for (final (text, isRead) in [
        (many('<a>', size ~/ 2) + many('</a>', size ~/ 2 ~/ 3 * 4), false),
        ('<a>${'<b>x</b>' * 74999}</a>', true),
        ('<a${[for (var i = 0; i < 1000; i++) ' a$i=""'].join()}/>', true),
        (many('<a>'), false),
        ('<a>${many('&amp;')}</a>', true),
        ('<a>${many('<![CDATA[')}', false),
        ('<a>${many('<!--')}', false),
        ('<a>${many('<?a ')}', false),
        ('<a ${many(' ')}/>', true),
        ('<a ${many('b="" ')}/>', false),
        ('<!DOCTYPE a [${many('%a;')}', false),
        ('<!DOCTYPE a [${many('<!--')}', false),
        ('<!DOCTYPE a [${many('<!ENTITY a "')}', false),
      ]) {
        final name = text.substring(0, 20);
        expect(_parse(text) != null, isRead, reason: name);
      }
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    });

    test('text around the root is not well-formed', () {
      for (final text in ['<a/>x', 'x<a/>', '<a/><![CDATA[ ]]>']) {
        expect(_parse(text), isNull, reason: text);
      }
      expect(_parse(' \n<!-- x --><a/><?b?>\n'), isNotNull);
    });

    test('one byte order mark is skipped', () {
      expect(_parse('\uFEFF<a/>'), isNotNull);
      expect(_parse('\uFEFF\uFEFF<a/>'), isNull);
    });

    test('a document is of the namespace of the invoices', () {
      for (final name in ['nfeProc', 'resNFe', 'procEventoNFe', 'resEvento']) {
        DocumentType typeOf(String namespace) =>
            _unzipped(_gzipped('<$name xmlns="$namespace"/>')).type;
        expect(typeOf('x'), DocumentType.other);
        expect(typeOf(nfe), isNot(DocumentType.other));
      }
    });
  });

  group('receivedInvoice.R10', () {
    test('a request shows nothing', () {
      for (final fn in ['listSince', 'getByNsu', 'getByKey']) {
        final shown = '${requestOf(fn)}';
        expect(shown, startsWith("Instance of '"));
        expectNoSecret(shown);
      }
    });

    test('no proxy, no file and no log, whatever the environment', () async {
      final folder = Directory.systemTemp.createTempSync();
      addTearDown(() => folder.deleteSync(recursive: true));
      final server = await serve(const {'text': 'empty'});
      const proxy = 'http://127.0.0.1:1';
      final child = await _child(
        {
          'baseUrl': 'https://127.0.0.1:${server.port}/',
          'serverCaPem': invented.serverRoot.pem,
        },
        environment: {
          'SSLKEYLOGFILE': '${folder.path}/keys',
          'TMPDIR': folder.path,
          for (final name in ['HTTPS_PROXY', 'HTTP_PROXY', 'ALL_PROXY']) ...{
            name: proxy,
            name.toLowerCase(): proxy,
          },
          'NO_PROXY': '',
          'no_proxy': '',
        },
      );
      expect(child, (out: 'done', err: ''));
      expect(server.seen, hasLength(1));
      expect(folder.listSync(), isEmpty);
    });
  });
}
