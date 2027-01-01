package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;

import br.com.brasilinterface.apis.ReceivedInvoice.DocumentType;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Base64;
import java.util.Objects;
import java.util.zip.CRC32;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

/** The gzip and the XML of a document, where the cases every language shares say nothing. */
class ReceivedInvoiceDocumentTest {
  private static final byte[] MEMBER =
      ReceivedInvoiceCases.gzip("<a/>".getBytes(StandardCharsets.UTF_8));
  private static final byte[] EMPTY = ReceivedInvoiceCases.gzip(new byte[0]);

  private static DocumentType typeOf(byte[] gzip) {
    String text = "<docZip>" + Base64.getEncoder().encodeToString(gzip) + "</docZip>";
    var zipped = Objects.requireNonNull(Xml.rootOf(text, 2));
    return ReceivedInvoiceDocument.documentOf(zipped).type();
  }

  private static byte[] joined(byte[]... parts) {
    var all = new ByteArrayOutputStream();
    for (byte[] part : parts) {
      all.writeBytes(part);
    }
    return all.toByteArray();
  }

  /** The gzip with one byte changed. A negative place counts from the end. */
  private static byte[] changed(byte[] gzip, int at, int value) {
    byte[] copy = gzip.clone();
    copy[at < 0 ? copy.length + at : at] = (byte) value;
    return copy;
  }

  /** The member with these flags, and these bytes after the ten that every header has. */
  private static byte[] withHeader(int flags, byte[] more) {
    byte[] start = changed(Arrays.copyOf(MEMBER, 10), 3, flags);
    return joined(start, more, Arrays.copyOfRange(MEMBER, 10, MEMBER.length));
  }

  /** The GZIPInputStream of the JDK calls itself for each one, until the stack is full. */
  @Test
  void readsManyEmptyMembers() {
    byte[][] members = new byte[100_000][];
    Arrays.fill(members, EMPTY);
    members[0] = MEMBER;
    assertEquals(DocumentType.OTHER, typeOf(joined(members)));
  }

  /** RFC 1952, 2.3.1.2: a reader must refuse the flags it does not know, in each member. */
  @ParameterizedTest
  @ValueSource(ints = {0x20, 0x40, 0x80})
  void refusesGzipWithReservedFlags(int flags) {
    assertEquals(DocumentType.UNREADABLE, typeOf(changed(MEMBER, 3, flags)));
    assertEquals(DocumentType.UNREADABLE, typeOf(joined(MEMBER, changed(EMPTY, 3, flags))));
  }

  /** The two first bytes, the method, the checksum and the length (RFC 1952, 2.3.1). */
  @ParameterizedTest
  @ValueSource(ints = {0, 1, 2, -8, -4})
  void checksEachMember(int at) {
    assertEquals(DocumentType.UNREADABLE, typeOf(changed(MEMBER, at, 0x55)));
    assertEquals(DocumentType.UNREADABLE, typeOf(joined(MEMBER, changed(EMPTY, at, 0x55))));
  }

  @Test
  void refusesGzipCutAnywhere() {
    byte[] two = joined(MEMBER, EMPTY);
    for (int length = 0; length < two.length; length++) {
      var type = length == MEMBER.length ? DocumentType.OTHER : DocumentType.UNREADABLE;
      assertEquals(type, typeOf(Arrays.copyOf(two, length)), "cut at " + length);
    }
  }

  /** The extra field, the name, the comment and the checksum of the header (RFC 1952, 2.3.1). */
  @Test
  void skipsTheRestOfTheHeader() {
    byte[] more = {2, 0, 'x', 0, 'n', 0, 'c', 0};
    var crc = new CRC32();
    crc.update(changed(Arrays.copyOf(MEMBER, 10), 3, 0x1e));
    crc.update(more);
    byte[] sum = {(byte) crc.getValue(), (byte) (crc.getValue() >> 8)};
    byte[] whole = withHeader(0x1e, joined(more, sum));
    assertEquals(DocumentType.OTHER, typeOf(withHeader(0x1c, more)));
    assertEquals(DocumentType.OTHER, typeOf(whole));
    assertEquals(DocumentType.UNREADABLE, typeOf(changed(whole, 18, ~sum[0])));
    assertEquals(DocumentType.UNREADABLE, typeOf(withHeader(0x04, new byte[] {-1, -1})));
  }

  /** The depth counts elements, not the text in the last one (receivedInvoice.R5). */
  @Test
  void readsTextInsideNinetyNineOthers() {
    assertNotNull(Xml.rootOf("<x>".repeat(100) + "text" + "</x>".repeat(100), 1000));
    assertNull(Xml.rootOf("<x>".repeat(101) + "</x>".repeat(101), 1000));
  }
}
