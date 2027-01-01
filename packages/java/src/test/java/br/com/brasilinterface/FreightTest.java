package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import br.com.brasilinterface.Freight.FreightInput;
import br.com.brasilinterface.Freight.FreightResult;
import java.util.Optional;
import org.jspecify.annotations.Nullable;
import org.junit.jupiter.api.Test;

class FreightTest {
  private static final String DAY = "2026-10-15";
  private static final String CARGO = "granel_solido";

  @Test
  void nullEmptyReturnCountsAsNone() throws ReflectiveOperationException {
    Object[] parts = {DAY, "A", CARGO, 7L, "300", null};
    FreightInput fields =
        (FreightInput) FreightInput.class.getDeclaredConstructors()[0].newInstance(parts);
    assertEquals("3289.82", Freight.calculate(fields).floor());
  }

  @Test
  void givesTheFloorAndTheCoefficientsUsed() {
    assertEquals(
        new FreightResult(
            "3289.82",
            "8.2316",
            "820.34",
            7,
            "Portaria SUROC nº 22/2026",
            "2026-09-30",
            "2027-01-06"),
        Freight.calculate(trip(DAY, "A", CARGO, 7, "300")));
  }

  @Test
  void adds92PercentOfTheDistanceCostOfAnEmptyReturn() {
    assertEquals("5561.74", Freight.calculate(withReturn("300")).floor());
    assertEquals("3289.82", Freight.calculate(withReturn("0")).floor());
  }

  @Test
  void readsThePlacesOfDistances() {
    // 123.4 x 8.2316 + 820.34 = 1836.11944
    assertEquals("1836.12", Freight.calculate(trip(DAY, "A", CARGO, 7, "123.4")).floor());
  }

  @Test
  void roundsTiesUp() {
    assertEquals("709.91", Freight.calculate(trip(DAY, "A", CARGO, 3, "30")).floor());
  }

  @Test
  void usesTheNextLowerAxleColumn() {
    assertEquals(7, Freight.calculate(trip(DAY, "A", CARGO, 8, "300")).axles());
    assertEquals(9, Freight.calculate(trip(DAY, "A", CARGO, 12, "300")).axles());
    assertEquals(9, Freight.calculate(trip(DAY, "A", CARGO, Long.MAX_VALUE, "300")).axles());
    assertEquals(2, Freight.calculate(trip(DAY, "A", CARGO, 2, "300")).axles());
    assertEquals(4, Freight.calculate(trip(DAY, "B", CARGO, 3, "300")).axles());
    assertEquals(
        6, Freight.calculate(trip(DAY, "A", "carga_granel_pressurizada", 7, "300")).axles());
  }

  @Test
  void takesTheFirstAndTheLastDayOfTheTable() {
    assertEquals("3289.82", Freight.calculate(trip("2026-09-30", "A", CARGO, 7, "300")).floor());
    assertEquals("3289.82", Freight.calculate(trip("2027-01-06", "A", CARGO, 7, "300")).floor());
  }

  @Test
  void refusesBadDates() {
    refuses(trip("2026-02-30", "A", CARGO, 7, "300"), ErrorKind.INVALID_INPUT, "freight.R1", "");
    refuses(trip(null, "A", CARGO, 7, "300"), ErrorKind.INVALID_INPUT, "freight.R1", "");
  }

  @Test
  void refusesDaysWithNoTable() {
    refuses(trip("2026-09-29", "A", CARGO, 7, "300"), ErrorKind.OUT_OF_RANGE, "freight.R3", "");
    refuses(trip("2027-07-21", "A", CARGO, 7, "300"), ErrorKind.OUT_OF_RANGE, "freight.R3", "");
  }

  @Test
  void refusesBadArguments() {
    refusesArgument(null, "freight.R1", "fields");
    refusesArgument(trip(DAY, "A", CARGO, 7, "0"), "freight.R2", "distanceKm");
    refusesArgument(trip(DAY, "A", CARGO, 7, "1.2345"), "freight.R2", "distanceKm");
    refusesArgument(trip(DAY, "A", CARGO, 7, null), "freight.R2", "distanceKm");
    refusesArgument(withReturn("-1"), "freight.R2", "emptyReturnKm");
    refusesArgument(trip(DAY, "A", CARGO, 1, "300"), "freight.R4", "axles");
    refusesArgument(trip(DAY, "E", CARGO, 7, "300"), "freight.R5", "table");
    refusesArgument(trip(DAY, null, CARGO, 7, "300"), "freight.R5", "table");
    refusesArgument(trip(DAY, "A", "madeira", 7, "300"), "freight.R5", "cargo");
    refusesArgument(trip(DAY, "A", null, 7, "300"), "freight.R5", "cargo");
  }

  private static FreightInput trip(
      @Nullable String date,
      @Nullable String table,
      @Nullable String cargo,
      long axles,
      @Nullable String distanceKm) {
    return new FreightInput(date, table, cargo, axles, distanceKm, Optional.empty());
  }

  private static FreightInput withReturn(String emptyReturnKm) {
    return new FreightInput(DAY, "A", CARGO, 7, "300", Optional.of(emptyReturnKm));
  }

  private static void refusesArgument(@Nullable FreightInput fields, String rule, String field) {
    refuses(fields, ErrorKind.INVALID_ARGUMENT, rule, field);
  }

  private static void refuses(
      @Nullable FreightInput fields, ErrorKind kind, String rule, String field) {
    var ex = assertThrows(BrasilInterfaceException.class, () -> Freight.calculate(fields));
    assertEquals(kind, ex.getKind());
    assertEquals("freight.calculate", ex.getFunction());
    assertEquals(rule, ex.getRule());
    assertEquals(field, ex.getField().orElse(""));
  }
}
