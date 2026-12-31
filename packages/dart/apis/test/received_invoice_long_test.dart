// Long values in a reply take neither the stack nor the time.
import 'package:brasil_interface_apis/src/http.dart' show mebibyte;
import 'package:test/test.dart';

import 'received_invoice_support.dart';

void main() {
  test('an NSU of 15 MiB is read as a number', () async {
    Future<Object?> ask(String nsu) async {
      final server = await serve({
        'text': 'page',
        'replace': [
          ['{documents}', '<docZip NSU="$nsu" schema="s">!</docZip>'],
        ],
      });
      return await call(requestOf('getByNsu'), optionsFor(server.port));
    }

    await expectFailure(ask('7' * (15 * mebibyte)), const {
      'kind': 'upstream',
      'rule': 'receivedInvoice.R6',
      'field': null,
    });
    expect(await ask('${'0' * (15 * mebibyte)}7'), isNotNull);
  });

  test('spaces inside a position take no time', () async {
    final server = await serve({
      'text': 'empty',
      'replace': [
        ['<maxNSU>', '<maxNSU>1${' ' * 200000}'],
      ],
    });
    final watch = Stopwatch()..start();
    await expectFailure(
      call(requestOf('listSince'), optionsFor(server.port)),
      const {'kind': 'upstream', 'rule': 'receivedInvoice.R6', 'field': null},
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
