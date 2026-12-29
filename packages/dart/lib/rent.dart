/// Rent: the rent adjusted by the accumulated change of an index, month by
/// month, by the method of the Banco Central (rent.R1 to R8). Exact: `BigInt`,
/// never a float.
///
/// Import with a prefix: `import 'package:brasil_interface/rent.dart' as rent;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/normalise.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

final RegExp _amount = RegExp(r'^(?<whole>[0-9]+)(?:\.(?<cents>[0-9]{1,2}))?$');
final RegExp _rate = RegExp(
  r'^(?<sign>-?)(?<whole>[0-9]{1,3})(?:\.(?<places>[0-9]{1,10}))?$',
);
final BigInt _ten = BigInt.from(10);
final BigInt _one = _ten.pow(12); // 100%, in units of 0.0000000001%
final BigInt _limit = _ten.pow(14); // R8, in centavos
const int _factorPlaces = 8;

/// What [adjust] returns.
final class RentAdjustment {
  /// Creates the adjustment.
  const new({required this.amount, required this.factor});

  /// The adjusted rent, with two places: `1093.00`.
  final String amount;

  /// The accumulated factor of the index, with eight places: `1.09299949`.
  final String factor;
}

/// A monthly change (R2) in units of 0.0000000001%, or null when it is not one.
BigInt? _rateOf(String value) {
  final match = _rate.firstMatch(value);
  if (match == null) return null;
  final places = (match.namedGroup('places') ?? '').padRight(10, '0');
  final rate = BigInt.parse(
    '${match.namedGroup('sign')}${match.namedGroup('whole')}$places',
  );
  return rate > -_one ? rate : null;
}

/// `n / d`, rounded half up.
BigInt _rounded(BigInt n, BigInt d) => (BigInt.two * n + d) ~/ (BigInt.two * d);

/// A whole number of units as a decimal with [places] places.
String _decimal(BigInt units, int places) {
  final text = units.toString().padLeft(places + 1, '0');
  return '${text.substring(0, text.length - places)}'
      '.${text.substring(text.length - places)}';
}

/// The exact product of the monthly changes (R2 to R4), rounded to eight
/// places (R5).
BigInt _factorOf(String fn, List<String> monthlyRates) {
  final rates = <BigInt>[];
  for (final item in monthlyRates) {
    final rate = _rateOf(item);
    if (rate == null) {
      throw badArgument(
        fn,
        'monthlyRates',
        'rent.R2',
        'monthlyRates must be a list like 0.52',
      );
    }
    rates.add(rate);
  }
  if (rates.length < 12 || rates.length > 600) {
    throw badArgument(
      fn,
      'monthlyRates',
      'rent.R3',
      'monthlyRates must have 12 to 600 months',
    );
  }
  var product = BigInt.one;
  for (final rate in rates) {
    product *= _one + rate;
  }
  return _rounded(product * _ten.pow(_factorPlaces), _one.pow(rates.length));
}

/// The rent adjusted by the accumulated change of a price index, by the method
/// of the Banco Central (rent.R4). [amount] is the rent of today, like
/// `1500.00`. [monthlyRates] lists the change of each month in percent, like
/// `0.52`, from 12 to 600 months; `bcbSgs.ipca` gives them for the IPCA. A fall
/// of the index lowers the rent (rent.R7). Throws [BrasilInterfaceException]:
/// `invalid_argument` for bad [monthlyRates], `invalid_input` for a bad
/// [amount], `out_of_range` for a rent of one trillion or more.
RentAdjustment adjust(String amount, List<String> monthlyRates) {
  const fn = 'rent.adjust';
  final factor = _factorOf(fn, monthlyRates);
  final match = _amount.firstMatch(bounded(amount) ?? '');
  if (match == null) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      'rent.adjust',
      'rent.adjust: amount is not like 1234.5',
      rule: 'rent.R1',
    );
  }
  final cents = (match.namedGroup('cents') ?? '').padRight(2, '0');
  final today = BigInt.parse('${match.namedGroup('whole')!}$cents');
  final adjusted = _rounded(today * factor, _ten.pow(_factorPlaces));
  if (today >= _limit || adjusted >= _limit) {
    throw const BrasilInterfaceException(
      ErrorKind.outOfRange,
      'rent.adjust',
      'rent.adjust: the rent is one trillion or more',
      rule: 'rent.R8',
    );
  }
  return RentAdjustment(
    amount: _decimal(adjusted, 2),
    factor: _decimal(factor, _factorPlaces),
  );
}
