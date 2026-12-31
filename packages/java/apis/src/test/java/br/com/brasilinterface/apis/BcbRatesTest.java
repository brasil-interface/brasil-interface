package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.DefaultHostTest.assertDefaultHost;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.sun.net.httpserver.HttpServer;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;
import java.util.stream.Collectors;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

/** Isolated: the default host test replaces the shared client. */
@Isolated
class BcbRatesTest {
  private static String homeRow(int pos) {
    return "{\"Mes\":\"Out-2026\",\"Modalidade\":\"Financiamento imobiliário - Prefixado\","
        + "\"Posicao\":"
        + pos
        + ",\"InstituicaoFinanceira\":\"BANCO EXEMPLO S.A.\","
        + "\"TaxaJurosAoMes\":0.95,\"TaxaJurosAoAno\":12.00,"
        + "\"cnpj8\":\"00000001\",\"anoMes\":\"2026-10\"}";
  }

  private static String dailyRow(int pos) {
    return "{\"InicioPeriodo\":\"2026-12-01\",\"FimPeriodo\":\"2026-12-07\","
        + "\"codigoSegmento\":null,\"Segmento\":\"PESSOA FÍSICA\","
        + "\"codigoModalidade\":null,\"Modalidade\":\"Cheque especial - Prefixado\","
        + "\"Posicao\":"
        + pos
        + ",\"InstituicaoFinanceira\":\"BANCO EXEMPLO S.A.\","
        + "\"TaxaJurosAoMes\":2.5,\"TaxaJurosAoAno\":34.49,\"cnpj8\":\"00000001\"}";
  }

  private static void withServer(
      int status, String body, AtomicReference<String> pathRef, ThrowingConsumer urlConsumer)
      throws Exception {
    HttpServer server =
        HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    server.createContext(
        "/",
        exchange -> {
          pathRef.set(exchange.getRequestURI().toString());
          byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
          exchange.getResponseHeaders().set("Content-Type", "application/json");
          exchange.sendResponseHeaders(status, bytes.length);
          exchange.getResponseBody().write(bytes);
          exchange.close();
        });
    server.start();
    try {
      urlConsumer.accept("http://127.0.0.1:" + server.getAddress().getPort());
    } finally {
      server.stop(0);
    }
  }

  @FunctionalInterface
  private interface ThrowingConsumer {
    void accept(String url) throws Exception;
  }

  @Test
  void theCallsWithoutOptionsUseTheBcbHost() {
    assertDefaultHost(
        "{\"value\":[]}",
        "https://olinda.bcb.gov.br/olinda/servico/taxaJuros/versao/v2/odata/"
            + "TaxasJurosMensalPorMes?$filter=anoMes%20eq%20%272026-10%27"
            + "&$top=101&$skip=0&$format=json",
        () -> BcbRates.listHomeLoanRates(new BcbRates.HomeLoanRatesQuery("2026-10", null, null)));
    assertDefaultHost(
        "{\"value\":[]}",
        "https://olinda.bcb.gov.br/olinda/servico/taxaJuros/versao/v2/odata/"
            + "TaxasJurosDiariaPorInicioPeriodo?$filter=InicioPeriodo%20eq%20%272026-12-01%27"
            + "&$top=101&$skip=0&$format=json",
        () ->
            BcbRates.listDailyRates(new BcbRates.DailyRatesQuery("2026-12-01", null, null, null)));
    assertDefaultHost(
        "{\"value\":[{\"inicioPeriodo\":\"2026-12-08\",\"fimPeriodo\":\"2026-12-14\"}]}",
        "https://olinda.bcb.gov.br/olinda/servico/taxaJuros/versao/v2/odata/"
            + "ConsultaDatas?$filter=tipoModalidade%20eq%20%27D%27"
            + "&$orderby=inicioPeriodo%20desc&$format=json",
        BcbRates::listDailyPeriods);
  }

  @Test
  void listsHomeLoanDailyAndPeriods() throws Exception {
    var path = new AtomicReference<String>("");
    withServer(
        200,
        "{\"value\":[" + homeRow(1) + "]}",
        path,
        url -> {
          var page =
              BcbRates.listHomeLoanRates(
                  new BcbRates.HomeLoanRatesQuery(" 2026-10 ", "Banco's Crédito", 2L),
                  ClientOptions.builder().baseUrl(url).build());
          assertFalse(page.hasMore());
          assertEquals("12", page.items().getFirst().ratePerYear());
          assertTrue(String.valueOf(path.get()).contains("Banco%27%27s%20Cr%C3%A9dito"));
        });

    String home101 =
        IntStream.rangeClosed(1, 101)
            .mapToObj(BcbRatesTest::homeRow)
            .collect(Collectors.joining(",", "{\"value\":[", "]}"));
    withServer(
        200,
        home101,
        path,
        url -> {
          var page =
              BcbRates.listHomeLoanRates(
                  new BcbRates.HomeLoanRatesQuery("2026-10", null, null),
                  ClientOptions.builder().baseUrl(url).build());
          assertTrue(page.hasMore());
          assertEquals(100, page.items().size());
        });

    String daily101 =
        IntStream.rangeClosed(1, 101)
            .mapToObj(BcbRatesTest::dailyRow)
            .collect(Collectors.joining(",", "{\"value\":[", "]}"));
    withServer(
        200,
        daily101,
        path,
        url -> {
          var page =
              BcbRates.listDailyRates(
                  new BcbRates.DailyRatesQuery(
                      "2026-12-01", "PESSOA FÍSICA", "Cheque especial - Prefixado", 1L),
                  ClientOptions.builder().baseUrl(url).build());
          assertTrue(page.hasMore());
          assertEquals(100, page.items().size());
          assertEquals("PESSOA FÍSICA", page.items().getFirst().segment());
        });

    withServer(
        200,
        "{\"value\":[" + dailyRow(1) + "]}",
        path,
        url -> {
          var page =
              BcbRates.listDailyRates(
                  new BcbRates.DailyRatesQuery("2026-12-01", null, null, null),
                  ClientOptions.builder().baseUrl(url).build());
          assertFalse(page.hasMore());
        });

    withServer(
        200,
        "{\"value\":[{\"inicioPeriodo\":\"2026-12-08\",\"fimPeriodo\":\"2026-12-14\"}]}",
        path,
        url -> {
          var periods = BcbRates.listDailyPeriods(ClientOptions.builder().baseUrl(url).build());
          assertEquals(1, periods.size());
          assertEquals("2026-12-08", periods.getFirst().startDate());
        });

    withServer(
        200,
        "{\"value\":[" + homeRow(1).replace("\"Posicao\":1", "\"Posicao\":null") + "]}",
        path,
        url ->
            assertEquals(
                ApiErrorKind.UPSTREAM,
                assertThrows(
                        BrasilInterfaceApiException.class,
                        () ->
                            BcbRates.listHomeLoanRates(
                                new BcbRates.HomeLoanRatesQuery("2026-10", null, null),
                                ClientOptions.builder().baseUrl(url).build()))
                    .getKind()));

    withServer(
        200,
        "{\"value\":[" + dailyRow(1).replace("\"Posicao\":1", "\"Posicao\":null") + "]}",
        path,
        url ->
            assertEquals(
                ApiErrorKind.UPSTREAM,
                assertThrows(
                        BrasilInterfaceApiException.class,
                        () ->
                            BcbRates.listDailyRates(
                                new BcbRates.DailyRatesQuery("2026-12-01", null, null, null),
                                ClientOptions.builder().baseUrl(url).build()))
                    .getKind()));
  }

  @Test
  void validatesQueryInputs() {
    assertThrows(BrasilInterfaceApiException.class, () -> BcbRates.listHomeLoanRates(null));
    var badHome =
        List.of(
            new BcbRates.HomeLoanRatesQuery(null, null, null),
            new BcbRates.HomeLoanRatesQuery("2026-\uD800", null, null),
            new BcbRates.HomeLoanRatesQuery("x".repeat(257), null, null),
            new BcbRates.HomeLoanRatesQuery("   ", null, null),
            new BcbRates.HomeLoanRatesQuery("2026-13", null, null),
            new BcbRates.HomeLoanRatesQuery("2026-10", "   ", null),
            new BcbRates.HomeLoanRatesQuery("2026-10", null, 0L),
            new BcbRates.HomeLoanRatesQuery("2026-10", null, 10_000_001L));
    for (var q : badHome) {
      assertThrows(BrasilInterfaceApiException.class, () -> BcbRates.listHomeLoanRates(q));
    }

    assertThrows(BrasilInterfaceApiException.class, () -> BcbRates.listDailyRates(null));
    var badDaily =
        List.of(
            new BcbRates.DailyRatesQuery(null, null, null, null),
            new BcbRates.DailyRatesQuery("2026-02-30", null, null, null),
            new BcbRates.DailyRatesQuery("2026-12-01", "   ", null, null),
            new BcbRates.DailyRatesQuery("2026-12-01", null, "   ", null),
            new BcbRates.DailyRatesQuery("2026-12-01", null, null, 0L));
    for (var q : badDaily) {
      assertThrows(BrasilInterfaceApiException.class, () -> BcbRates.listDailyRates(q));
    }
  }
}
