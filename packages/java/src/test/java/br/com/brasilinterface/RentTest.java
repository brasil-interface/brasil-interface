package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

class RentTest {
  private static final List<String> FLAT = Collections.nCopies(12, "0.00");

  /** The flat year with its first month changed. */
  private static List<String> withFirst(String rate) {
    List<String> rates = new ArrayList<>(FLAT);
    rates.set(0, rate);
    return rates;
  }

  private static BrasilInterfaceException refused(Executable call) {
    return assertThrows(BrasilInterfaceException.class, call);
  }

  @Test
  void multipliesTheMonthlyChangesAndRoundsHalfUp() {
    Rent.RentAdjustment done = Rent.adjust("1000.00", Collections.nCopies(12, "1"));
    assertEquals("1126.83", done.amount());
    assertEquals("1.12682503", done.factor());
    assertEquals("1.01", Rent.adjust("1.00", withFirst("0.5")).amount());
  }

  @Test
  void keepsEveryMonthInTheFactorAtTheCapOf600() {
    assertEquals("1.00", Rent.adjust("1.00", Collections.nCopies(600, "0")).amount());
    assertEquals("1.00000000", Rent.adjust("1.00", Collections.nCopies(600, "0")).factor());
  }

  @Test
  void lowersTheRentWhenTheIndexFalls() {
    assertEquals("900.00", Rent.adjust("1000.00", withFirst("-10")).amount());
  }

  @Test
  void refusesMonthlyChangesOfTheWrongForm() {
    for (String rate : List.of("x", "-100", "-100.5", " 0.52", "0.52\n", "1234", "0.12345678901")) {
      assertEquals("rent.R2", refused(() -> Rent.adjust("1.00", withFirst(rate))).getRule());
    }
  }

  @Test
  void refusesMissingListAndNullItems() {
    List<String> withNull = new ArrayList<>(FLAT);
    withNull.set(3, null);
    assertEquals("rent.R2", refused(() -> Rent.adjust("1.00", null)).getRule());
    assertEquals("rent.R2", refused(() -> Rent.adjust("1.00", withNull)).getRule());
  }

  @Test
  void refusesFewerThan12OrMoreThan600Months() {
    assertEquals("rent.R3", refused(() -> Rent.adjust("x", List.of())).getRule());
    assertEquals(
        "rent.R3", refused(() -> Rent.adjust("1.00", Collections.nCopies(601, "0"))).getRule());
  }

  @Test
  void refusesAnAmountThatIsNotAnAmount() {
    BrasilInterfaceException bad = refused(() -> Rent.adjust("x", FLAT));
    assertEquals(ErrorKind.INVALID_INPUT, bad.getKind());
    assertEquals("rent.R1", bad.getRule());
    assertEquals("rent.R1", refused(() -> Rent.adjust(null, FLAT)).getRule());
    assertEquals("rent.R1", refused(() -> Rent.adjust("1.000", FLAT)).getRule());
    assertEquals("rent.R1", refused(() -> Rent.adjust("١.00", FLAT)).getRule());
  }

  @Test
  void checksTheChangesThenTheAmountThenTheLimit() {
    assertEquals("rent.R2", refused(() -> Rent.adjust("x", List.of("x"))).getRule());
    assertEquals("rent.R3", refused(() -> Rent.adjust("x", List.of())).getRule());
    assertEquals("rent.R1", refused(() -> Rent.adjust("x", FLAT)).getRule());
    for (String[] pair :
        new String[][] {{"1000000000000.00", "-50"}, {"999999999999.99", "0.01"}}) {
      BrasilInterfaceException over = refused(() -> Rent.adjust(pair[0], withFirst(pair[1])));
      assertEquals(ErrorKind.OUT_OF_RANGE, over.getKind());
      assertEquals("rent.R8", over.getRule());
    }
  }
}
