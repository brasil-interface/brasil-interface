import 'package:brasil_interface/legal_deadline.dart' as legal_deadline;
import 'package:test/test.dart';

/// An error of [kind] that names [rule].
Matcher failsWith(legal_deadline.ErrorKind kind, String rule) => throwsA(
  isA<legal_deadline.BrasilInterfaceException>()
      .having((e) => e.kind, 'kind', kind)
      .having((e) => e.rule, 'rule', rule),
);

/// One of the three functions, with its UF passed in.
typedef _Due = String Function(
  String date,
  int days,
  List<String> closed,
  String? uf,
);

final List<_Due> _all = [
  (date, days, closed, uf) =>
      legal_deadline.getCivilDueDate(date, days, closed, uf: uf),
  (date, days, closed, uf) =>
      legal_deadline.getCriminalDueDate(date, days, closed, uf: uf),
  (date, days, closed, uf) =>
      legal_deadline.getUrgentCriminalDueDate(date, days, closed, uf: uf),
  (date, days, closed, uf) =>
      legal_deadline.getAdministrativeDueDate(date, days, closed, uf: uf),
];

void main() {
  test('counts court business days in a civil deadline', () {
    expect(legal_deadline.getCivilDueDate('2026-03-02', 15, []), '2026-03-23');
    expect(
      legal_deadline.getCivilDueDate('2026-03-02', 15, [
        '2026-03-19',
        '2026-03-19',
      ]),
      '2026-03-24',
    );
    expect(
      legal_deadline.getCivilDueDate('2026-07-08', 1, [], uf: 'SP'),
      '2026-07-10',
    );
  });

  test('suspends the count from 20 December to 20 January', () {
    expect(legal_deadline.getCivilDueDate('2025-12-19', 5, []), '2026-01-27');
    expect(
      legal_deadline.getCriminalDueDate('2025-12-17', 5, []),
      '2026-01-23',
    );
    expect(
      legal_deadline.getUrgentCriminalDueDate('2025-12-17', 5, []),
      '2025-12-22',
    );
  });

  test('adds the holidays of the federal courts', () {
    // Carnival Monday, Holy Week, 11 August, 1 and 2 November, and
    // 20 December to 6 January.
    for (final (date, plain, court) in [
      ('2026-02-13', '2026-02-16', '2026-02-18'),
      ('2026-03-31', '2026-04-01', '2026-04-06'),
      ('2026-08-10', '2026-08-11', '2026-08-12'),
      ('2027-10-29', '2027-11-01', '2027-11-03'),
      ('2026-12-18', '2026-12-21', '2027-01-07'),
    ]) {
      expect(legal_deadline.getUrgentCriminalDueDate(date, 1, []), plain);
      expect(
        legal_deadline.getUrgentCriminalDueDate(
          date,
          1,
          [],
          federalCourt: true,
        ),
        court,
      );
    }
  });

  test(
    'moves a criminal or administrative due day that is not a business day',
    () {
      expect(
        legal_deadline.getCriminalDueDate('2026-03-05', 3, []),
        '2026-03-09',
      );
      expect(
        legal_deadline.getAdministrativeDueDate('2026-04-11', 10, []),
        '2026-04-22',
      );
      expect(
        legal_deadline.getAdministrativeDueDate('2026-03-02', 10, [
          '2026-03-12',
        ]),
        '2026-03-13',
      );
    },
  );

  test('checks the options, days, closedDays and date, in that order', () {
    const invalidArgument = legal_deadline.ErrorKind.invalidArgument;
    const invalidInput = legal_deadline.ErrorKind.invalidInput;
    const unsupported = legal_deadline.ErrorKind.unsupported;
    for (final due in _all) {
      expect(
        () => due('2026-03-02', 1, [], 'XX'),
        failsWith(invalidArgument, 'C-NORM-9'),
      );
      expect(
        () => due('2026-03-02', 1, [], 'ES'),
        failsWith(unsupported, 'legalDeadline.R9'),
      );
      for (final days in [0, -1]) {
        expect(
          () => due('2026-03-02', days, [], null),
          failsWith(invalidArgument, 'legalDeadline.R2'),
        );
      }
      for (final closed in [
        ['2026-02-30'],
        ['x'],
        ['2026-03-02', ''],
      ]) {
        expect(
          () => due('2026-03-02', 1, closed, null),
          failsWith(invalidArgument, 'legalDeadline.R3'),
        );
      }
      expect(
        () => due('2026-02-30', 1, [], null),
        failsWith(invalidInput, 'legalDeadline.R1'),
      );
      // Days comes before the date, and closedDays before the date too.
      expect(
        () => due('x', 0, [], null),
        failsWith(invalidArgument, 'legalDeadline.R2'),
      );
      expect(
        () => due('x', 1, ['x'], null),
        failsWith(invalidArgument, 'legalDeadline.R3'),
      );
    }
  });

  test('refuses a due day after 9999-12-31, at once for a huge count', () {
    const outOfRange = legal_deadline.ErrorKind.outOfRange;
    for (final due in _all) {
      for (final days in [1, 1 << 62]) {
        expect(
          () => due('9999-12-31', days, [], null),
          failsWith(outOfRange, 'legalDeadline.R14'),
        );
      }
    }
    expect(
      legal_deadline.getAdministrativeDueDate('9999-12-30', 1, []),
      '9999-12-31',
    );
  });

  test('does not change the list of closed days it is given', () {
    final closed = ['2026-03-19', '2026-03-19'];
    legal_deadline.getCivilDueDate('2026-03-02', 15, closed);
    expect(closed, ['2026-03-19', '2026-03-19']);
  });
}
