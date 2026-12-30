package br.com.brasilinterface;

import java.util.List;
import java.util.Locale;
import java.util.Objects;

/**
 * Invented people for tests (testPerson.R1 to R11). Test data only: the CPF, the phone and the name
 * can match those of a real person.
 */
public final class TestPerson {
  private static final String FN = "testPerson.fromSeed";
  private static final long MODULUS = 2_147_483_647L;
  private static final List<String> FEMALE =
      Objects.requireNonNull(Data.TEST_PERSON_NAMES.get("female"));
  private static final List<String> MALE =
      Objects.requireNonNull(Data.TEST_PERSON_NAMES.get("male"));
  private static final List<String> FAMILY =
      Objects.requireNonNull(Data.TEST_PERSON_NAMES.get("family"));
  private static final List<Place> PLACES =
      Rows.of(Data.TEST_PERSON_PLACES).stream()
          .map(
              c ->
                  new Place(
                      c[0],
                      c[1],
                      c[2],
                      c[3],
                      Integer.parseInt(c[4]),
                      Integer.parseInt(c[5]),
                      Integer.parseInt(c[6])))
          .toList();

  private TestPerson() {}

  /** What {@link #fromSeed} returns. Every field is invented. */
  public record FakePerson(
      String name,
      String sex,
      String birthDate,
      String motherName,
      String cpf,
      String email,
      String phone,
      String street,
      String number,
      String neighborhood,
      String city,
      String municipalityCode,
      String uf,
      String cep) {}

  /** A row of the places table (testPerson.R6). */
  private record Place(
      String uf,
      String city,
      String municipalityCode,
      String ddd,
      int cepStart,
      int cepEnd,
      int cpfRegion) {}

  /** The draws of one seed (R2): each call gives the next whole number from 0 to {@code n - 1}. */
  private static final class Draws {
    private long state;

    Draws(long seed) {
      state = seed;
      draw(1);
      draw(1);
    }

    int draw(int n) {
      state = state * 48_271L % MODULUS;
      return (int) (state % n);
    }

    String pick(List<String> list) {
      return list.get(draw(list.size()));
    }
  }

  /**
   * Creates an invented person whose fields fit each other. The same {@code seed}, a whole number
   * from 1 to 2147483646, gives the same person in every language of the library. Test data only.
   * Throws {@link BrasilInterfaceException} ({@code invalid_input}) for any other seed.
   */
  public static FakePerson fromSeed(long seed) {
    if (seed < 1 || seed >= MODULUS) {
      throw new BrasilInterfaceException(
          ErrorKind.INVALID_INPUT,
          FN,
          "testPerson.R1",
          FN + ": seed must be a whole number from 1 to 2147483646");
    }
    Draws draws = new Draws(seed);
    // The order of the draws is part of the contract (R2).
    String sex = draws.draw(2) == 0 ? "F" : "M";
    String first = draws.pick("F".equals(sex) ? FEMALE : MALE);
    int i = draws.draw(FAMILY.size());
    String last = FAMILY.get((i + 1 + draws.draw(FAMILY.size() - 1)) % FAMILY.size());
    String motherName = draws.pick(FEMALE) + " " + FAMILY.get(i);
    int year = 1950 + draws.draw(55);
    int month = 1 + draws.draw(12);
    int day = 1 + draws.draw(28);
    String birthDate = year + "-" + padded(month, 2) + "-" + padded(day, 2);
    Place place = PLACES.get(draws.draw(PLACES.size()));
    String cpf = cpfOf(place.cpfRegion(), draws);
    String phone = place.ddd() + "9" + padded(draws.draw(100_000_000), 8);
    int cepStart = place.cepStart();
    String cep = padded(cepStart + draws.draw(place.cepEnd() - cepStart + 1), 8);
    String number = String.valueOf(1 + draws.draw(9999));
    return new FakePerson(
        first + " " + FAMILY.get(i) + " " + last,
        sex,
        birthDate,
        motherName,
        cpf,
        (first + "." + last + "." + seed + "@example.com").toLowerCase(Locale.ROOT),
        phone,
        "Rua de Teste",
        number,
        "Bairro de Teste",
        place.city(),
        place.municipalityCode(),
        place.uf(),
        cep);
  }

  /** A CPF whose ninth digit is the fiscal region of its UF (R7). */
  private static String cpfOf(int region, Draws draws) {
    int first = draws.draw(9);
    int start = first + (first >= region ? 1 : 0);
    String digits = start + padded(draws.draw(10_000_000), 7) + region;
    return withCheckDigit(withCheckDigit(digits));
  }

  /** The digits and the next check digit of a CPF (cpf.R3, cpf.R4). */
  private static String withCheckDigit(String digits) {
    int[] weights = new int[digits.length()];
    for (int i = 0; i < weights.length; i++) {
      weights[i] = weights.length + 1 - i;
    }
    return digits + Digits.mod11(Digits.weightedSum(digits, 0, weights));
  }

  /** {@code n} with zeros on the left, to {@code length} digits. */
  private static String padded(int n, int length) {
    String digits = String.valueOf(n);
    return "0".repeat(length - digits.length()) + digits;
  }
}
