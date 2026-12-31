/// Minimum freight floor: the lowest lawful price of a full-load truck trip, by
/// the ANTT table in force on the day (freight.R1 to R7). Exact: `BigInt`,
/// never a float.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/freight.dart' as freight;`
library;

import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/generated/freight_data.dart';
import 'package:brasil_interface/src/iso_date.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

const String _fn = 'freight.calculate';
final RegExp _distance = RegExp(
  r'^(?<whole>[0-9]{1,6})(?:\.(?<places>[0-9]{1,3}))?$',
);

/// One cent, in the unit of the exact sum: 0.001 km x R$ 0.0001 x 0.01.
final BigInt _cent = BigInt.from(10000000);

/// A trip for [calculate].
final class FreightInput {
  /// Creates a trip.
  const new({
    required this.date,
    required this.table,
    required this.cargo,
    required this.axles,
    required this.distanceKm,
    this.emptyReturnKm,
  });

  /// The day of the trip, `YYYY-MM-DD`.
  final String date;

  /// The ANTT table: `A`, `B`, `C` or `D` (freight.R5).
  final String table;

  /// The cargo type, like `granel_solido` (freight.R5).
  final String cargo;

  /// Every axle of the vehicle combination, 2 or more (freight.R4).
  final int axles;

  /// The loaded distance, like `300` or `123.4`.
  final String distanceKm;

  /// The distance of the empty return, when its payment is due.
  final String? emptyReturnKm;
}

/// What [calculate] returns.
final class FreightResult {
  /// Creates the result.
  const new({
    required this.floor,
    required this.ccd,
    required this.cc,
    required this.axles,
    required this.act,
    required this.validFrom,
    required this.validUntil,
  });

  /// The minimum freight floor in reais: `3289.82`.
  final String floor;

  /// The distance coefficient, in reais per kilometre.
  final String ccd;

  /// The loading and unloading coefficient, in reais.
  final String cc;

  /// The axle column used, which can differ from the count asked (freight.R4).
  final int axles;

  /// The official act of the table.
  final String act;

  /// The first day of the table.
  final String validFrom;

  /// The last day of the table.
  final String validUntil;
}

/// A distance in metres (R2), or null when it is not one.
BigInt? _metresOf(String value) {
  final match = _distance.firstMatch(value);
  if (match == null) return null;
  final places = (match.namedGroup('places') ?? '').padRight(3, '0');
  return BigInt.parse('${match.namedGroup('whole')}$places');
}

/// A coefficient without its point, in units of its last place.
BigInt _units(String decimal) => BigInt.parse(decimal.replaceFirst('.', ''));

/// The coefficients in force on the day for the vehicle and the cargo
/// (R3 to R5).
(String, String, String, String, String, String, String, String) _rowFor(
  FreightInput fields,
) {
  final date = fields.date;
  final inForce = freightFreight.where(
    (r) => r.$1.compareTo(date) <= 0 && date.compareTo(r.$2) <= 0,
  );
  if (inForce.isEmpty) {
    throw const BrasilInterfaceException(
      ErrorKind.outOfRange,
      _fn,
      '$_fn: no official table for this date in this version',
      rule: 'freight.R3',
    );
  }
  final axles = fields.axles;
  if (axles < 2) {
    throw badArgument(_fn, 'axles', 'freight.R4', 'axles must be 2 or more');
  }
  final ofTable = inForce.where((r) => r.$4 == fields.table);
  if (ofTable.isEmpty) {
    throw badArgument(_fn, 'table', 'freight.R5', 'table must be A, B, C or D');
  }
  final ofCargo = ofTable.where((r) => r.$5 == fields.cargo);
  if (ofCargo.isEmpty) {
    throw badArgument(_fn, 'cargo', 'freight.R5', 'unknown cargo type');
  }
  // From fewer to more axles: the last column up to the count asked, or else
  // the first one (R4).
  return ofCargo.lastWhere(
    (r) => int.parse(r.$6) <= axles,
    orElse: () => ofCargo.first,
  );
}

/// The minimum price of a full-load truck trip, by the ANTT table in force on
/// the day (freight.R3, freight.R6). The toll is not part of it and is paid on
/// top. Throws [BrasilInterfaceException]: `invalid_input` for a bad `date`,
/// `out_of_range` for a day with no official table in this version,
/// `invalid_argument` for any other bad field.
FreightResult calculate(FreightInput fields) {
  if (parseDay(fields.date) == null) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      _fn,
      '$_fn: date is not a real YYYY-MM-DD day',
      rule: 'freight.R1',
    );
  }
  final loaded = _metresOf(fields.distanceKm);
  if (loaded == null || loaded == BigInt.zero) {
    throw badArgument(
      _fn,
      'distanceKm',
      'freight.R2',
      'distanceKm must be above zero, like 123.4',
    );
  }
  final empty = _metresOf(fields.emptyReturnKm ?? '0');
  if (empty == null) {
    throw badArgument(
      _fn,
      'emptyReturnKm',
      'freight.R2',
      'emptyReturnKm must be like 123.4',
    );
  }
  final (validFrom, validUntil, act, _, _, column, ccd, cc) = _rowFor(fields);
  final hundredths = loaded * BigInt.from(100) + empty * BigInt.from(92);
  final sum = hundredths * _units(ccd) + _units(cc) * _cent;
  final cents = '${(sum + _cent ~/ BigInt.two) ~/ _cent}';
  final point = cents.length - 2;
  return FreightResult(
    floor: '${cents.substring(0, point)}.${cents.substring(point)}',
    ccd: ccd,
    cc: cc,
    axles: int.parse(column),
    act: act,
    validFrom: validFrom,
    validUntil: validUntil,
  );
}
