package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.time.Duration;
import java.util.List;
import java.util.Optional;
import java.util.function.Function;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

/** BrasilAPI argument checks, which raise before any request, and a 400 that has no refusal. */
class BrasilApiTest {
  @Test
  void yearOrCityIdOutsideItsRangeIsInvalidArgument() {
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> BrasilApi.holidays(2200));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> BrasilApi.cptec(Long.MAX_VALUE));
  }

  @Test
  void textThatIsNotValidUtf8IsInvalidInputBeforeAnyRequest() {
    assertKind(ApiErrorKind.INVALID_INPUT, () -> BrasilApi.cnpj("0000000000\uD80011"));
    assertKind(ApiErrorKind.INVALID_INPUT, () -> BrasilApi.ddd("1\uD800"));
    assertKind(
        ApiErrorKind.INVALID_INPUT, () -> BrasilApi.registroBrAvailability("exemplo\uD800.br"));
  }

  @Test
  void domainLongerThan253CharactersIsInvalidArgument() {
    String longest = "a".repeat(251) + ".br";
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> BrasilApi.registroBrAvailability(longest));
  }

  @Test
  void theEdgesOfTheYearAndCityRangesAreSent() throws Exception {
    String empty = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n[]";
    String missing = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n";
    try (LocalServer server =
        new LocalServer(
            LocalServer.reply(empty),
            LocalServer.reply(empty),
            LocalServer.reply(missing),
            LocalServer.reply(missing))) {
      ClientOptions options =
          ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
      assertEquals(List.of(), BrasilApi.holidays(1900, options));
      assertEquals(List.of(), BrasilApi.holidays(2199, options));
      assertEquals(Optional.empty(), BrasilApi.cptec(1, options));
      assertEquals(Optional.empty(), BrasilApi.cptec(9_007_199_254_740_991L, options));
      assertEquals(
          List.of(
              "GET /api/feriados/v1/1900 HTTP/1.1",
              "GET /api/feriados/v1/2199 HTTP/1.1",
              "GET /api/cptec/v1/clima/previsao/1 HTTP/1.1",
              "GET /api/cptec/v1/clima/previsao/9007199254740991 HTTP/1.1"),
          server.requestLines());
    }
  }

  @Test
  void domainOf253CharactersIsSent() throws Exception {
    String domain = "a".repeat(250) + ".br";
    String json = "{\"fqdn\":\"" + domain + "\",\"status\":\"AVAILABLE\"}";
    String reply = "HTTP/1.1 200 OK\r\nContent-Length: " + json.length() + "\r\n\r\n" + json;
    try (LocalServer server = new LocalServer(LocalServer.reply(reply))) {
      ClientOptions options =
          ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
      assertEquals(
          new BrasilApi.DomainAvailability(domain, true),
          BrasilApi.registroBrAvailability(domain, options));
    }
  }

  @Test
  void http400WithNoRefusalIsUpstream() throws Exception {
    String refused = "HTTP/1.1 400 Bad Request\r\nContent-Length: 2\r\n\r\n{}";
    try (LocalServer server = new LocalServer(LocalServer.reply(refused))) {
      ClientOptions options =
          ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
      assertKind(ApiErrorKind.UPSTREAM, () -> BrasilApi.ncm("84713012", options));
    }
  }

  @Test
  void longRunOfZerosIsTrimmedAtTheEndOnly() throws Exception {
    String zeros = "0".repeat(100_000);
    String body =
        "[{\"nome\":\"Long\",\"valor\":2."
            + zeros
            + "},{\"nome\":\"Digits\",\"valor\":2."
            + zeros
            + "1}]";
    String ok = "HTTP/1.1 200 OK\r\nContent-Length: " + body.length() + "\r\n\r\n" + body;
    try (LocalServer server = new LocalServer(LocalServer.reply(ok))) {
      ClientOptions options =
          ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(5)).build();
      List<BrasilApi.Rate> rates = BrasilApi.rates(options);
      assertEquals("2." + zeros + "1", rates.get(0).value());
      assertEquals("2", rates.get(1).value());
    }
  }

  @Test
  void replyWithTheWrongDigitCountIsUpstream() throws Exception {
    String isbn =
        "{\"isbn\":\"8535902775\",\"title\":\"T\",\"subtitle\":null,"
            + "\"authors\":[\"A\"],\"publisher\":null,\"year\":null}";
    String ncm =
        "{\"codigo\":\"8471301\",\"descricao\":\"D\","
            + "\"data_inicio\":\"2000-01-01\",\"data_fim\":\"9999-12-31\"}";
    String cnpj =
        "{\"cnpj\":\"00344163000191\",\"razao_social\":\"X\",\"nome_fantasia\":\"\","
            + "\"descricao_situacao_cadastral\":\"ATIVA\",\"data_inicio_atividade\":null,"
            + "\"municipio\":\"B\",\"uf\":\"DF\",\"cep\":\"1234567\"}";
    assertReplyIsUpstream(isbn, options -> BrasilApi.isbn("9788535902778", options));
    assertReplyIsUpstream(ncm, options -> BrasilApi.ncm("84713012", options));
    assertReplyIsUpstream(cnpj, options -> BrasilApi.cnpj("00344163000191", options));
  }

  private static void assertReplyIsUpstream(String json, Function<ClientOptions, Object> call)
      throws Exception {
    String reply = "HTTP/1.1 200 OK\r\nContent-Length: " + json.length() + "\r\n\r\n" + json;
    try (LocalServer server = new LocalServer(LocalServer.reply(reply))) {
      ClientOptions options =
          ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
      assertKind(ApiErrorKind.UPSTREAM, () -> call.apply(options));
    }
  }

  private static void assertKind(ApiErrorKind kind, Executable call) {
    assertEquals(kind, assertThrows(BrasilInterfaceApiException.class, call).getKind());
  }
}
