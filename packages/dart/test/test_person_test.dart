import 'package:brasil_interface/cep.dart' as cep;
import 'package:brasil_interface/cpf.dart' as cpf;
import 'package:brasil_interface/municipality.dart' as municipality;
import 'package:brasil_interface/phone.dart' as phone;
import 'package:brasil_interface/test_person.dart' as test_person;
import 'package:test/test.dart';

void main() {
  test('gives the same person for the same seed, and another for the next', () {
    final person = test_person.fromSeed(1);
    final again = test_person.fromSeed(1);
    expect(
      (again.name, again.cpf, again.cep),
      (person.name, person.cpf, person.cep),
    );
    expect(test_person.fromSeed(2).cpf, isNot(person.cpf));
  });

  test('gives fields that fit each other', () {
    for (var seed = 1; seed <= 500; seed++) {
      final person = test_person.fromSeed(seed);
      expect(cpf.isValid(person.cpf), isTrue);
      expect(phone.isValidMobile(person.phone), isTrue);
      expect(cep.getState(person.cep).uf, person.uf);
      final city = municipality.getByCode(person.municipalityCode)!;
      expect((city.name, city.uf), (person.city, person.uf));
      expect(person.name.split(' ')[1], person.motherName.split(' ')[1]);
    }
  });

  test('refuses a seed that is not a whole number from 1 to 2147483646', () {
    for (final seed in [0, 2147483647]) {
      expect(
        () => test_person.fromSeed(seed),
        throwsA(
          isA<test_person.BrasilInterfaceException>()
              .having((e) => e.kind, 'kind', test_person.ErrorKind.invalidInput)
              .having((e) => e.rule, 'rule', 'testPerson.R1'),
        ),
      );
    }
  });
}
