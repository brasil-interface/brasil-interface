package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;

import br.com.brasilinterface.apis.ReceivedInvoice.DocumentType;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Objects;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

/** The gzip and the XML of a document, where the cases every language shares say nothing. */
class ReceivedInvoiceDocumentTest {
  /** RFC 1952, 2.3.1.2: a reader must refuse the flags it does not know. */
  @ParameterizedTest
  @CsvSource({"0, OTHER", "32, UNREADABLE", "128, UNREADABLE"})
  void refusesGzipWithReservedFlags(int flags, DocumentType type) {
    byte[] gzip = ReceivedInvoiceCases.gzip("<a/>".getBytes(StandardCharsets.UTF_8));
    gzip[3] = (byte) flags;
    String text = "<docZip>" + Base64.getEncoder().encodeToString(gzip) + "</docZip>";
    var zipped = Objects.requireNonNull(Xml.rootOf(text, 2));
    assertEquals(type, ReceivedInvoiceDocument.documentOf(zipped).type());
  }

  /** The depth counts elements, not the text in the last one (receivedInvoice.R5). */
  @Test
  void readsTextInsideNinetyNineOthers() {
    assertNotNull(Xml.rootOf("<x>".repeat(100) + "text" + "</x>".repeat(100), 1000));
    assertNull(Xml.rootOf("<x>".repeat(101) + "</x>".repeat(101), 1000));
  }
}
