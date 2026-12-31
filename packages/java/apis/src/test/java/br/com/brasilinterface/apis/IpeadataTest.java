package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.Collections;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

final class IpeadataTest {
  private static final String FULL_META =
      "{\"SERCODIGO\":\"S\",\"SERNOME\":\"Name\",\"SERCOMENTARIO\":null,"
          + "\"SERATUALIZACAO\":\"2026-01-01T00:00:00Z\",\"BASNOME\":\"Macro\","
          + "\"FNTSIGLA\":\"IBGE\",\"FNTNOME\":\"IBGE\",\"FNTURL\":\"www.ibge.gov.br\","
          + "\"PERNOME\":\"Mensal\",\"UNINOME\":\"-\",\"MULNOME\":null,\"SERSTATUS\":\"A\","
          + "\"TEMCODIGO\":9,\"PAICODIGO\":\"BRA\",\"SERNUMERICA\":false}";

  private static String ok(String body) {
    return "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "
        + body.length()
        + "\r\n\r\n"
        + body;
  }

  private static ClientOptions at(LocalServer server) {
    return ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
  }

  private static void assertMetaUpstream(String body) throws Exception {
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(body)))) {
      BrasilInterfaceApiException err =
          assertThrows(
              BrasilInterfaceApiException.class, () -> Ipeadata.getMetadata("S", at(server)));
      assertEquals(ApiErrorKind.UPSTREAM, err.getKind());
    }
  }

  private static void assertValuesUpstream(String body) throws Exception {
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(body)))) {
      BrasilInterfaceApiException err =
          assertThrows(
              BrasilInterfaceApiException.class, () -> Ipeadata.getValues("S", at(server)));
      assertEquals(ApiErrorKind.UPSTREAM, err.getKind());
    }
  }

  @Test
  void encodesQuotesAndPunctuation() throws Exception {
    try (LocalServer server =
        new LocalServer(
            LocalServer.reply(ok("{\"value\":[]}")), LocalServer.reply(ok("{\"value\":[]}")))) {
      assertTrue(Ipeadata.getMetadata("A'B*Cé", at(server)).isEmpty());
      assertEquals(List.of(), Ipeadata.getValues("A'B*C", at(server)));
      assertEquals(
          List.of(
              "GET /api/odata4/Metadados('A%27%27B%2AC%C3%A9') HTTP/1.1",
              "GET /api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC') HTTP/1.1"),
          server.requestLines());
    }
  }

  @Test
  void expandsDecimalsAndReadsMetadata() throws Exception {
    String payload =
        "{\"value\":["
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1979-12-01T00:00:00-02:00\","
            + "\"VALVALOR\":7.6183E-09,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-01-01\","
            + "\"VALVALOR\":1.23e+4,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-02-01\","
            + "\"VALVALOR\":-0.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-03-01\","
            + "\"VALVALOR\":null,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-04-01\","
            + "\"VALVALOR\":64360,\"NIVNOME\":\"E\",\"TERCODIGO\":\"1\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-05-01\","
            + "\"VALVALOR\":12.50,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-06-01\","
            + "\"VALVALOR\":12.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-07-01\","
            + "\"VALVALOR\":0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}"
            + "]}";
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(payload)))) {
      List<Ipeadata.SeriesValue> rows = Ipeadata.getValues("S", at(server));
      assertEquals(
          List.of(
              Optional.of("0.0000000076183"),
              Optional.of("12300"),
              Optional.of("0"),
              Optional.empty(),
              Optional.of("64360"),
              Optional.of("12.5"),
              Optional.of("12"),
              Optional.of("0")),
          rows.stream().map(Ipeadata.SeriesValue::value).toList());
    }
    try (LocalServer server =
        new LocalServer(LocalServer.reply(ok("{\"value\":[" + FULL_META + "]}")))) {
      assertEquals(Optional.of(false), Ipeadata.getMetadata("S", at(server)).get().numeric());
    }
    String nullNumeric = "{\"value\":[" + FULL_META.replace("false", "null") + "]}";
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(nullNumeric)))) {
      assertTrue(Ipeadata.getMetadata("S", at(server)).get().numeric().isEmpty());
    }
  }

  /**
   * Many rows of the longest number a reply may have (DEC-800). BigDecimal is too slow for them:
   * its time is quadratic in the digits.
   */
  @Test
  void expandsLongDecimalsInTime() {
    String digits = "9".repeat(9_998);
    String zeros = "0".repeat(9_998);
    assertTimeoutPreemptively(
        Duration.ofSeconds(5),
        () -> {
          assertEquals("-" + digits, valueOf("-" + digits));
          assertEquals("0." + digits, valueOf("0." + digits));
          assertEquals("1" + zeros, valueOf("1" + zeros));
          assertEquals("1", valueOf("1." + zeros));
          assertEquals("0", valueOf("0." + zeros));
        });
  }

  @Test
  void longerNumberIsUpstream() {
    BrasilInterfaceApiException error =
        assertThrows(BrasilInterfaceApiException.class, () -> valueOf("0." + "9".repeat(9_999)));
    assertEquals(ApiErrorKind.UPSTREAM, error.getKind());
  }

  /** The value in a reply of 400 rows, all with this number. */
  private static String valueOf(String number) throws Exception {
    String row =
        "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-01-01\",\"VALVALOR\":"
            + number
            + ",\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}";
    String payload = "{\"value\":[" + String.join(",", Collections.nCopies(400, row)) + "]}";
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(payload)))) {
      return Ipeadata.getValues("S", at(server)).get(399).value().orElseThrow();
    }
  }

  @Test
  void rejectsInvalidInputsAndUpstreamShapes() throws Exception {
    assertThrows(BrasilInterfaceApiException.class, () -> Ipeadata.getMetadata(""));
    assertThrows(BrasilInterfaceApiException.class, () -> Ipeadata.getValues(""));
    assertThrows(BrasilInterfaceApiException.class, () -> Ipeadata.getMetadata(null));
    assertThrows(BrasilInterfaceApiException.class, () -> Ipeadata.getMetadata("\uD800"));
    assertThrows(BrasilInterfaceApiException.class, () -> Ipeadata.getMetadata("x".repeat(257)));
    assertMetaUpstream("[]");
    assertMetaUpstream("{}");
    assertMetaUpstream("{\"value\":[1]}");
    assertMetaUpstream("{\"value\":[" + FULL_META + "," + FULL_META + "]}");
    assertMetaUpstream("{\"value\":[{\"SERCODIGO\":\"S\"}]}");
    assertMetaUpstream("{\"value\":[" + FULL_META.replace("false", "\"yes\"") + "]}");
    assertMetaUpstream("{\"value\":[" + FULL_META.replace("9", "1.5") + "]}");
    assertMetaUpstream("{\"value\":[" + FULL_META.replace("9", "-2147483649") + "]}");
    assertMetaUpstream("{\"value\":[" + FULL_META.replace("9", "2147483648") + "]}");
    assertMetaUpstream("{\"value\":[" + FULL_META.replace("9", "999999999999") + "]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"bad\","
            + "\"VALVALOR\":1,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\\n\","
            + "\"VALVALOR\":1.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-02-30T00:00:00Z\","
            + "\"VALVALOR\":1,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\","
            + "\"VALVALOR\":\"1\",\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\","
            + "\"VALVALOR\":1e-325,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\","
            + "\"VALVALOR\":1e325,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
    assertValuesUpstream(
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\","
            + "\"VALVALOR\":1e99999,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}");
  }
}
