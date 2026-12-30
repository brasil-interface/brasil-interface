package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

class IbsCbsTest {
  @Test
  void effectiveRateComputesReductionWithHalfEvenRounding() {
    assertEquals(9000L, IbsCbs.effectiveRate(9000L, 0L));
    assertEquals(3600L, IbsCbs.effectiveRate(9000L, 600_000L));
    assertEquals(2L, IbsCbs.effectiveRate(3L, 500_000L));
    assertEquals(2L, IbsCbs.effectiveRate(5L, 500_000L));
    assertEquals(1L, IbsCbs.effectiveRate(1L, 300_000L));
    assertEquals(0L, IbsCbs.effectiveRate(9000L, 1_000_000L));
  }

  @Test
  void effectiveRateRejectsOutOfRangeValues() {
    assertInvalidEffectiveRate(-1L, 0L);
    assertInvalidEffectiveRate(0L, -1L);
    assertInvalidEffectiveRate(1_000_001L, 0L);
    assertInvalidEffectiveRate(0L, 1_000_001L);
  }

  @Test
  void calculateComputesAmountsAndTotals() {
    assertEquals(
        new IbsCbs.IbsCbsResult(900L, 100L, 0L, 100L, 1000L),
        IbsCbs.calculate(new IbsCbs.IbsCbsInput(100_000L, 9000L, 1000L, 0L, 0L)));
    assertEquals(
        new IbsCbs.IbsCbsResult(3520L, 4400L, 2680L, 7080L, 10_600L),
        IbsCbs.calculate(new IbsCbs.IbsCbsInput(100_000L, 88_000L, 110_000L, 67_000L, 600_000L)));
  }

  @Test
  void calculateHandlesLargeBaseWithoutOverflow() {
    long base = 1_000_000_000_000_000L;
    assertEquals(
        new IbsCbs.IbsCbsResult(
            9_000_000_000_000L, 1_000_000_000_000L, 0L, 1_000_000_000_000L, 10_000_000_000_000L),
        IbsCbs.calculate(new IbsCbs.IbsCbsInput(base, 9000L, 1000L, 0L, 0L)));
  }

  @Test
  void calculateRejectsNullInput() {
    var ex = assertThrows(BrasilInterfaceException.class, () -> IbsCbs.calculate(null));
    assertEquals(ErrorKind.INVALID_ARGUMENT, ex.getKind());
    assertEquals("ibsCbs.calculate", ex.getFunction());
    assertEquals("ibsCbs.R1", ex.getRule());
    assertEquals("fields", ex.getField().orElse(""));
  }

  @Test
  void calculateRejectsInvalidInputs() {
    assertInvalidCalculate(-1L, 9000L, 1000L, 0L, 0L);
    assertInvalidCalculate(100_000L, -1L, 1000L, 0L, 0L);
    assertInvalidCalculate(100_000L, 9000L, 1_000_001L, 0L, 0L);
    assertInvalidCalculate(100_000L, 9000L, 1000L, -1L, 0L);
    assertInvalidCalculate(100_000L, 9000L, 1000L, 0L, 1_000_001L);
  }

  private static void assertInvalidEffectiveRate(long nominal, long reduction) {
    var ex =
        assertThrows(
            BrasilInterfaceException.class, () -> IbsCbs.effectiveRate(nominal, reduction));
    assertEquals(ErrorKind.INVALID_INPUT, ex.getKind());
    assertEquals("ibsCbs.effectiveRate", ex.getFunction());
    assertEquals("ibsCbs.R1", ex.getRule());
  }

  private static void assertInvalidCalculate(
      long baseCents, long cbsRate, long ibsUfRate, long ibsMunRate, long reductionRate) {
    var input = new IbsCbs.IbsCbsInput(baseCents, cbsRate, ibsUfRate, ibsMunRate, reductionRate);
    var ex = assertThrows(BrasilInterfaceException.class, () -> IbsCbs.calculate(input));
    assertEquals(ErrorKind.INVALID_INPUT, ex.getKind());
    assertEquals("ibsCbs.calculate", ex.getFunction());
    assertEquals("ibsCbs.R1", ex.getRule());
  }
}
