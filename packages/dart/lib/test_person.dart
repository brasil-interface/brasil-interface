/// Test person: an invented person, with a name, birth date, CPF, phone and
/// address that fit each other. The same seed gives the same person in every
/// language of the library. **Test data only**: the CPF, the phone and the name
/// can match those of a real person.
///
/// Import with a prefix:
/// `import 'package:brasil_interface/test_person.dart' as test_person;`
library;

import 'package:brasil_interface/src/digits.dart';
import 'package:brasil_interface/src/errors.dart';
import 'package:brasil_interface/src/generated/test_person_data.dart';

export 'package:brasil_interface/src/errors.dart'
    show BrasilInterfaceException, ErrorKind;

const int _modulus = 2147483647;

/// What [fromSeed] returns. Every field is invented.
final class FakePerson {
  /// Creates the person.
  const new({
    required this.name,
    required this.sex,
    required this.birthDate,
    required this.motherName,
    required this.cpf,
    required this.email,
    required this.phone,
    required this.street,
    required this.number,
    required this.neighborhood,
    required this.city,
    required this.municipalityCode,
    required this.uf,
    required this.cep,
  });

  /// First name and two surnames, without accents.
  final String name;

  /// `F` or `M`.
  final String sex;

  /// An ISO date, from 1950 to 2004.
  final String birthDate;

  /// The first name and the surname of the mother.
  final String motherName;

  /// 11 digits with the right check digits, of the fiscal region of [uf].
  final String cpf;

  /// An address at the reserved domain `example.com`.
  final String email;

  /// A mobile: 11 digits, with the area code of [city].
  final String phone;

  /// Always `Rua de Teste`.
  final String street;

  /// A number from 1 to 9999, as text.
  final String number;

  /// Always `Bairro de Teste`.
  final String neighborhood;

  /// The capital of [uf].
  final String city;

  /// The IBGE code of [city].
  final String municipalityCode;

  /// The two-letter UF.
  final String uf;

  /// 8 digits, in a range of [uf]. It may not exist.
  final String cep;
}

/// The draws of a seed (R2): each call gives the next whole number from 0 to
/// `n - 1`.
int Function(int) _drawer(int seed) {
  var state = seed;
  int draw(int n) {
    state = (state * 48271) % _modulus;
    return state % n;
  }

  draw(1);
  draw(1);
  return draw;
}

String _padded(int n, int length) => n.toString().padLeft(length, '0');

/// The digits and the next check digit of a CPF (cpf.R3, cpf.R4).
String _withCheckDigit(String digits) {
  final weights = [
    for (var i = 0; i < digits.length; i++) digits.length + 1 - i,
  ];
  return '$digits${mod11(weightedSum(digits, weights))}';
}

/// A CPF whose ninth digit is the fiscal region (R7).
String _cpfOf(int region, int Function(int) draw) {
  final first = draw(9);
  final start = first + (first >= region ? 1 : 0);
  final base = '$start${_padded(draw(10000000), 7)}$region';
  return _withCheckDigit(_withCheckDigit(base));
}

/// Creates an invented person for tests, whose fields fit each other.
/// **Test data only**: the CPF, the phone and the name can match those of a
/// real person. [seed] is a whole number from 1 to 2147483646; any other value
/// throws [BrasilInterfaceException] (`invalid_input`).
FakePerson fromSeed(int seed) {
  if (seed < 1 || seed >= _modulus) {
    throw const BrasilInterfaceException(
      ErrorKind.invalidInput,
      'testPerson.fromSeed',
      'testPerson.fromSeed: seed must be a whole number from 1 to 2147483646',
      rule: 'testPerson.R1',
    );
  }
  final draw = _drawer(seed);
  String pick(List<String> list) => list[draw(list.length)];
  final female = testPersonNames['female']!;
  final male = testPersonNames['male']!;
  final family = testPersonNames['family']!;
  // The order of the draws is part of the contract (R2).
  final sex = draw(2) == 0 ? 'F' : 'M';
  final first = pick(sex == 'F' ? female : male);
  final i = draw(family.length);
  final lastDraw = draw(family.length - 1);
  final last = family[(i + 1 + lastDraw) % family.length];
  final motherName = '${pick(female)} ${family[i]}';
  final year = 1950 + draw(55);
  final month = 1 + draw(12);
  final day = 1 + draw(28);
  final birthDate = '$year-${_padded(month, 2)}-${_padded(day, 2)}';
  final place = testPersonPlaces[draw(testPersonPlaces.length)];
  final (uf, city, municipalityCode, ddd, cepStart, cepEnd, cpfRegion) = place;
  final cpf = _cpfOf(int.parse(cpfRegion), draw);
  final phone = '${ddd}9${_padded(draw(100000000), 8)}';
  final from = int.parse(cepStart);
  final cep = _padded(from + draw(int.parse(cepEnd) - from + 1), 8);
  final number = 1 + draw(9999);
  return FakePerson(
    name: '$first ${family[i]} $last',
    sex: sex,
    birthDate: birthDate,
    motherName: motherName,
    cpf: cpf,
    email: '$first.$last.$seed@example.com'.toLowerCase(),
    phone: phone,
    street: 'Rua de Teste',
    number: '$number',
    neighborhood: 'Bairro de Teste',
    city: city,
    municipalityCode: municipalityCode,
    uf: uf,
    cep: cep,
  );
}
