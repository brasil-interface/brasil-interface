package br.com.brasilinterface;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;

import java.util.Arrays;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

class JsonReaderTest {
  private static void invalid(String text) {
    assertSame(JsonReader.INVALID, JsonReader.parse(text), text);
  }

  @Test
  void readsEveryKindOfValue() {
    Map<?, ?> read =
        assertInstanceOf(
            Map.class, JsonReader.parse(" {\"a\":[1,-0.5e+3,true,false,null,\"x\"],\"b\":{}} "));
    assertEquals(Arrays.asList(1.0, -500.0, true, false, null, "x"), read.get("a"));
    assertEquals(Map.of(), read.get("b"));
    assertEquals(-0.0, JsonReader.parse("-0"));
    assertEquals(100000.0, JsonReader.parse("1E5"));
    assertNull(JsonReader.parse("null"));
  }

  @Test
  void repeatedKeyKeepsTheLastValue() {
    assertEquals(Map.of("a", "2"), JsonReader.parse("{\"a\":\"1\",\"a\":\"2\"}"));
  }

  @Test
  void readsEveryEscape() {
    // The JSON text is the escapes as written, a unicode escape last.
    String json = "\"\\\"\\\\\\/\\b\\f\\n\\r\\t\\u00e9\"";
    assertEquals("\"\\/" + "\b\f\n\r\t" + (char) 0xE9, JsonReader.parse(json));
  }

  @Test
  void hexDigitsAreAcceptedInEitherCase() {
    assertEquals(String.valueOf((char) 0xE9), JsonReader.parse("\"\\u00E9\""));
  }

  @Test
  void surrogatePairIsOneCharacterAndLoneSurrogateIsKept() {
    String pair = new String(Character.toChars(0x1F600));
    assertEquals(pair, JsonReader.parse("\"\\ud83d\\ude00\""));
    assertEquals(String.valueOf((char) 0xD800), JsonReader.parse("\"\\ud800\""));
  }

  @Test
  void badEscapeIsRefused() {
    invalid("\"\\x\"");
    invalid("\"\\u12\"");
    invalid("\"\\u12G4\"");
    invalid("\"\\u");
    invalid("\"\\u12zz\"");
    invalid("\"\\u12-4\"");
  }

  @Test
  void controlCharacterInTextIsRefused() {
    invalid("\"a" + (char) 1 + "b\"");
    invalid("\"line\nbreak\"");
    invalid("\"unterminated");
  }

  @Test
  void numberFollowsTheJsonGrammar() {
    invalid("01");
    invalid("1.");
    invalid("-");
    invalid("1e");
    invalid("1e+");
    invalid("+1");
    invalid(".5");
    invalid("[1,]");
    invalid("{\"a\":1,}");
  }

  @Test
  void notJsonIsRefused() {
    invalid("");
    invalid("   ");
    invalid("NaN");
    invalid("Infinity");
    invalid("'a'");
    invalid("tru");
    invalid("nul");
    invalid("{1:2}");
    invalid("{\"a\" 1}");
    invalid("[1 2]");
    invalid("{} // comment");
    invalid("{} x");
    invalid("{}{}");
  }

  @Test
  void nestingIsBoundedAt64() {
    String sixtyFour = "[".repeat(64) + "]".repeat(64);
    assertInstanceOf(List.class, JsonReader.parse(sixtyFour));
    invalid("[".repeat(65) + "]".repeat(65));
  }

  @Test
  void longArrayIsRead() {
    String items = "1,".repeat(100_000) + "1";
    List<?> read = assertInstanceOf(List.class, JsonReader.parse("[" + items + "]"));
    assertEquals(100_001, read.size());
  }
}
