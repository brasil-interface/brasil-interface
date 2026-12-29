package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

final class IpeadataTest {
  private static String ok(String body) {
    return "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "
        + body.length()
        + "\r\n\r\n"
        + body;
  }

  private static ClientOptions at(LocalServer server) {
    return ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
  }

  @Test
  void encodesQuotesAndPunctuation() throws Exception {
    try (LocalServer server =
        new LocalServer(
            LocalServer.reply(ok("{\"value\":[]}")), LocalServer.reply(ok("{\"value\":[]}")))) {
      assertTrue(Ipeadata.getMetadata("A'B*C", at(server)).isEmpty());
      assertEquals(List.of(), Ipeadata.getValues("A'B*C", at(server)));
      assertEquals(
          List.of(
              "GET /api/odata4/Metadados('A%27%27B%2AC') HTTP/1.1",
              "GET /api/odata4/ValoresSerie(SERCODIGO='A%27%27B%2AC') HTTP/1.1"),
          server.requestLines());
    }
  }

  @Test
  void expandsScientificNotationAndRejectsOverflow() throws Exception {
    String payload =
        "{\"value\":["
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1979-12-01T00:00:00-02:00\","
            + "\"VALVALOR\":7.6183E-09,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-01-01\","
            + "\"VALVALOR\":1.23e4,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-02-01\","
            + "\"VALVALOR\":-0.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"},"
            + "{\"SERCODIGO\":\"S\",\"VALDATA\":\"1980-03-01\","
            + "\"VALVALOR\":null,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}"
            + "]}";
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(payload)))) {
      List<Ipeadata.SeriesValue> rows = Ipeadata.getValues("S", at(server));
      assertEquals(
          List.of(
              Optional.of("0.0000000076183"),
              Optional.of("12300"),
              Optional.of("0"),
              Optional.empty()),
          rows.stream().map(Ipeadata.SeriesValue::value).toList());
    }
    String bad =
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\","
            + "\"VALVALOR\":1e325,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}";
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(bad)))) {
      BrasilInterfaceApiException err =
          assertThrows(
              BrasilInterfaceApiException.class, () -> Ipeadata.getValues("S", at(server)));
      assertEquals(ApiErrorKind.UPSTREAM, err.getKind());
    }
    String badDate =
        "{\"value\":[{\"SERCODIGO\":\"S\",\"VALDATA\":\"2024-01-01\\n\","
            + "\"VALVALOR\":1.0,\"NIVNOME\":\"\",\"TERCODIGO\":\"\"}]}";
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(badDate)))) {
      BrasilInterfaceApiException err =
          assertThrows(
              BrasilInterfaceApiException.class, () -> Ipeadata.getValues("S", at(server)));
      assertEquals(ApiErrorKind.UPSTREAM, err.getKind());
    }
  }
}
