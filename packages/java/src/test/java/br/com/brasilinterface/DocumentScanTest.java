package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.List;
import org.junit.jupiter.api.Test;

class DocumentScanTest {
  private static final String CPF = "17286809725";
  private static final String CNPJ = "12.abc.345/01de-35";
  private static final String EMOJI = new String(Character.toChars(0x1F600));
  private static final int MAX = 1_000_000;

  @Test
  void findsEachDocumentWithItsPositionInCodePoints() {
    assertEquals(
        List.of(
            new DocumentScan.DocumentMatch("cpf", CPF, 2, 13),
            new DocumentScan.DocumentMatch("cnpj", "12ABC34501DE35", 16, 34)),
        DocumentScan.find(EMOJI + " " + CPF + ", " + EMOJI + CNPJ));
  }

  @Test
  void masksEachDocumentAndKeepsTheRest() {
    assertEquals(
        "a ***.868.097-**\n**.***.***/****-** b",
        DocumentScan.mask("a " + CPF + "\n" + CNPJ + " b"));
  }

  @Test
  void goesOnFromTheNextPositionAfterRefusedCandidate() {
    assertEquals(1, DocumentScan.find("172.868.097-26." + CPF).size());
    assertEquals(List.of(), DocumentScan.find("00000000000000 111.111.111-11"));
  }

  @Test
  void refusesAnAdjacentLetterOrDigit() {
    assertEquals(List.of(), DocumentScan.find("x" + CPF));
    assertEquals(List.of(), DocumentScan.find(CPF + "1"));
  }

  @Test
  void refusesWhatIsNotTextWithDocumentScanR1() {
    String half = String.valueOf((char) 0xD800) + "a";
    for (String value : new String[] {null, half}) {
      BrasilInterfaceException find =
          assertThrows(BrasilInterfaceException.class, () -> DocumentScan.find(value));
      assertEquals(ErrorKind.INVALID_INPUT, find.getKind());
      assertEquals("documentScan.find", find.getFunction());
      assertEquals("documentScan.R1", find.getRule());
      BrasilInterfaceException mask =
          assertThrows(BrasilInterfaceException.class, () -> DocumentScan.mask(value));
      assertEquals("documentScan.mask", mask.getFunction());
      assertEquals("documentScan.R1", mask.getRule());
    }
  }

  @Test
  void takesOneMillionCodePointsAndRefusesOneMore() {
    String tail = " " + CPF;
    String text = EMOJI.repeat(MAX - tail.length()) + tail;
    assertEquals(MAX, DocumentScan.find(text).get(0).end());
    assertEquals(EMOJI.repeat(MAX - tail.length()) + " ***.868.097-**", DocumentScan.mask(text));
    assertEquals(
        "documentScan.R1",
        assertThrows(BrasilInterfaceException.class, () -> DocumentScan.find(text + " "))
            .getRule());
    assertEquals(
        "documentScan.R1",
        assertThrows(BrasilInterfaceException.class, () -> DocumentScan.mask(EMOJI.repeat(MAX + 1)))
            .getRule());
  }

  @Test
  void answersFastOnTextFullOfNearMatches() {
    long started = System.nanoTime();
    assertEquals(List.of(), DocumentScan.find("172.868.097-26.".repeat(60_000)));
    assertTrue(System.nanoTime() - started < Duration.ofSeconds(5).toNanos());
  }
}
