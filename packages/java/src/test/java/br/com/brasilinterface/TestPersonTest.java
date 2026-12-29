package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class TestPersonTest {
  @Test
  void givesTheSamePersonForTheSameSeedAndAnotherForTheNext() {
    assertEquals(TestPerson.fromSeed(1), TestPerson.fromSeed(1));
    assertNotEquals(TestPerson.fromSeed(1), TestPerson.fromSeed(2));
  }

  @Test
  void givesFieldsThatFitEachOther() {
    for (long seed = 1; seed <= 500; seed++) {
      TestPerson.FakePerson person = TestPerson.fromSeed(seed);
      assertTrue(Cpf.isValid(person.cpf()));
      assertTrue(Phone.isValidMobile(person.phone()));
      assertEquals(person.uf(), Cep.getState(person.cep()).uf());
      Municipality.MunicipalityInfo city =
          Municipality.getByCode(person.municipalityCode()).orElseThrow();
      assertEquals(person.city(), city.name());
      assertEquals(person.uf(), city.uf());
      assertEquals(person.name().split(" ", -1)[1], person.motherName().split(" ", -1)[1]);
    }
  }

  @Test
  void refusesSeedsOutsideTheRange() {
    for (long seed : new long[] {0L, 2_147_483_647L, -1L}) {
      BrasilInterfaceException e =
          assertThrows(BrasilInterfaceException.class, () -> TestPerson.fromSeed(seed));
      assertEquals(ErrorKind.INVALID_INPUT, e.getKind());
      assertEquals("testPerson.R1", e.getRule());
    }
  }
}
