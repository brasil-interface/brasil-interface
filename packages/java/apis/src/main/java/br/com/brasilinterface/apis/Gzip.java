package br.com.brasilinterface.apis;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.BufferUnderflowException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.zip.CRC32;
import java.util.zip.DataFormatException;
import java.util.zip.Inflater;

/**
 * A gzip of one or more members (RFC 1952). The {@code GZIPInputStream} of the JDK calls itself for
 * each empty member, until the stack is full, and skips bytes after the end.
 */
final class Gzip {
  private static final int MAGIC = 0x8b1f;
  private static final int DEFLATE = 8;
  private static final int CHECKSUM = 0x02;
  private static final int EXTRA = 0x04;
  private static final int NAME = 0x08;
  private static final int COMMENT = 0x10;
  private static final int RESERVED = 0xe0;
  private static final int TIME_AND_SYSTEM = 6; // the time, the extra flags and the system
  private static final int CHUNK = 8192;

  private Gzip() {}

  /** The text of all the members. It stops at the limit, before a gzip bomb ends. */
  static byte[] textOf(byte[] packed, int limit) throws IOException {
    ByteBuffer in = ByteBuffer.wrap(packed).order(ByteOrder.LITTLE_ENDIAN);
    ByteArrayOutputStream text = new ByteArrayOutputStream();
    Inflater inflater = new Inflater(true);
    try {
      do {
        skipHeader(in);
        inflater.reset();
        readMember(in, inflater, text, limit);
      } while (in.hasRemaining());
      return text.toByteArray();
    } catch (DataFormatException | BufferUnderflowException e) {
      throw new IOException("bad gzip", e);
    } finally {
      inflater.end();
    }
  }

  private static void skipHeader(ByteBuffer in) throws IOException {
    final int start = in.position();
    int magic = Short.toUnsignedInt(in.getShort());
    int method = in.get();
    int flags = in.get();
    check(magic == MAGIC && method == DEFLATE && (flags & RESERVED) == 0);
    in.get(new byte[TIME_AND_SYSTEM]);
    if ((flags & EXTRA) != 0) {
      in.get(new byte[Short.toUnsignedInt(in.getShort())]);
    }
    if ((flags & NAME) != 0) {
      skipText(in);
    }
    if ((flags & COMMENT) != 0) {
      skipText(in);
    }
    if ((flags & CHECKSUM) != 0) {
      CRC32 crc = new CRC32();
      crc.update(in.slice(start, in.position() - start));
      check(in.getShort() == (short) crc.getValue());
    }
  }

  /** Skips a text and the zero at its end. */
  private static void skipText(ByteBuffer in) {
    byte each = in.get();
    while (each != 0) {
      each = in.get();
    }
  }

  private static void readMember(
      ByteBuffer in, Inflater inflater, ByteArrayOutputStream text, int limit)
      throws IOException, DataFormatException {
    CRC32 crc = new CRC32();
    byte[] chunk = new byte[CHUNK];
    inflater.setInput(in);
    while (!inflater.finished()) {
      int length = inflater.inflate(chunk);
      // It gives nothing before the end only when the bytes are over.
      check((length > 0 || inflater.finished()) && text.size() + length <= limit);
      crc.update(chunk, 0, length);
      text.write(chunk, 0, length);
    }
    check(in.getInt() == (int) crc.getValue() && in.getInt() == (int) inflater.getBytesWritten());
  }

  private static void check(boolean good) throws IOException {
    if (!good) {
      throw new IOException("bad gzip, or over the limit");
    }
  }
}
