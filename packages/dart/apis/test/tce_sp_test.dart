import 'package:brasil_interface_apis/src/respond.dart';
import 'package:brasil_interface_apis/tce_sp.dart' as tce_sp;
import 'package:test/test.dart';

void main() {
  group('tceSp', () {
    test('rejects invalid queries before any request', () async {
      final cases = [
        (
          tce_sp.RevenueQuery(municipality: 'a' * 257, year: 2024, month: 1),
          'municipality',
        ),
        (
          const tce_sp.RevenueQuery(
            municipality: '../admin',
            year: 2024,
            month: 1,
          ),
          'municipality',
        ),
        (
          const tce_sp.RevenueQuery(municipality: 'alfa', year: 2013, month: 1),
          'year',
        ),
        (
          const tce_sp.RevenueQuery(municipality: 'alfa', year: 2101, month: 1),
          'year',
        ),
        (
          const tce_sp.RevenueQuery(municipality: 'alfa', year: 2024, month: 0),
          'month',
        ),
        (
          const tce_sp.RevenueQuery(
            municipality: 'alfa',
            year: 2024,
            month: 13,
          ),
          'month',
        ),
      ];
      for (final (query, field) in cases) {
        await expectLater(
          () => tce_sp.listRevenues(query),
          throwsA(
            isA<tce_sp.BrasilInterfaceApiException>()
                .having((e) => e.kind, 'kind', tce_sp.ErrorKind.invalidArgument)
                .having((e) => e.field, 'field', field)
                .having((e) => e.rule, 'rule', 'tceSp.R2'),
          ),
        );
      }
    });

    test('checks options before query', () async {
      await expectLater(
        () => tce_sp.listRevenues(
          const tce_sp.RevenueQuery(municipality: 'bad!', year: 1, month: 99),
          timeout: Duration.zero,
        ),
        throwsA(
          isA<tce_sp.BrasilInterfaceApiException>()
              .having((e) => e.field, 'field', 'timeout')
              .having((e) => e.rule, 'rule', 'C-NET-2'),
        ),
      );
    });

    test('eval rejects non-object and bad field types', () async {
      final nonObj = await respond(
        '{"fn":"tceSp.listRevenues","args":["bad"]}',
      );
      expect(nonObj['error'], containsPair('field', 'query'));
      final badYear = await respond(
        '{"fn":"tceSp.listRevenues",'
        '"args":[{"municipality":"alfa","year":"bad","month":1}]}',
      );
      expect(badYear['error'], containsPair('field', 'year'));
    });
  });
}
