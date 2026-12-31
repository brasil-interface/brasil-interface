package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

@Isolated("one test replaces the shared client")
final class AneelTest {
  private static final String ANEEL_FLAGS =
      "{\"success\":true,\"result\":{\"total\":1,\"records\":[{\"_id\":1,"
          + "\"DatGeracaoConjuntoDados\":\"2026-12-01\",\"DatCompetencia\":\"2026-12-01\","
          + "\"NomBandeiraAcionada\":\"Verde\",\"VlrAdicionalBandeira\":\",00\"}]}}";
  private static final String ANEEL_DATASETS =
      "{\"success\":true,\"result\":{\"count\":1,\"results\":[{\"id\":\"ds-1\","
          + "\"name\":\"energia-exemplo\",\"title\":\"Energia Exemplo\",\"notes\":null,"
          + "\"organization\":{\"title\":\"ANEEL\"},\"num_resources\":1,"
          + "\"metadata_modified\":null,\"license_title\":\"\"}]}}";

  @Test
  void validatesPageAndQueryBeforeNetwork() {
    var badPage = assertThrows(BrasilInterfaceApiException.class, () -> Aneel.listTariffFlags(0));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, badPage.getKind());
    assertEquals(Optional.of("page"), badPage.getField());

    var tooHigh =
        assertThrows(BrasilInterfaceApiException.class, () -> Aneel.listTariffFlags(1_000_001));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, tooHigh.getKind());

    var nullQuery =
        assertThrows(BrasilInterfaceApiException.class, () -> Aneel.searchDatasets(null));
    assertEquals(Optional.of("query"), nullQuery.getField());

    var nullText =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> Aneel.searchDatasets(new Aneel.AneelDatasetSearchQuery(null, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_INPUT, nullText.getKind());

    var surrogate =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Aneel.searchDatasets(
                    new Aneel.AneelDatasetSearchQuery("\uD800", Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_INPUT, surrogate.getKind());

    var emptyQuery =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> Aneel.searchDatasets(new Aneel.AneelDatasetSearchQuery("   ", Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, emptyQuery.getKind());

    var longQuery =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Aneel.searchDatasets(
                    new Aneel.AneelDatasetSearchQuery("a".repeat(257), Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, longQuery.getKind());

    var badSearchPage =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Aneel.searchDatasets(
                    new Aneel.AneelDatasetSearchQuery("energia", Optional.of(0L))));
    assertEquals(Optional.of("page"), badSearchPage.getField());
  }

  @Test
  void rejectsBadEnvelopeAndOutOfRangeCount() throws IOException {
    var payload = new AtomicReference<>("[]");
    var server = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    server.createContext(
        "/",
        exchange -> {
          byte[] bytes = Objects.requireNonNull(payload.get()).getBytes(StandardCharsets.UTF_8);
          exchange.sendResponseHeaders(200, bytes.length);
          exchange.getResponseBody().write(bytes);
          exchange.close();
        });
    server.start();
    try {
      var opts =
          ClientOptions.builder()
              .baseUrl("http://127.0.0.1:" + server.getAddress().getPort())
              .build();
      for (String body :
          new String[] {
            "[]",
            "{\"success\":true,\"result\":[]}",
            "{\"success\":true,\"result\":{\"records\":[]}}",
            "{\"success\":true,\"result\":{\"total\":null,\"records\":[]}}",
            "{\"success\":true,\"result\":{\"total\":-1,\"records\":[]}}",
            "{\"success\":true,\"result\":{\"total\":9007199254740992,\"records\":[]}}",
          }) {
        payload.set(body);
        var err =
            assertThrows(BrasilInterfaceApiException.class, () -> Aneel.listTariffFlags(1, opts));
        assertEquals(ApiErrorKind.UPSTREAM, err.getKind());
      }
    } finally {
      server.stop(0);
    }
  }

  @Test
  void theAneelRoutesUseTheAneelHost() {
    String host = "https://dadosabertos.aneel.gov.br/api/3/action/";
    DefaultHostTest.assertDefaultHost(
        ANEEL_FLAGS,
        host
            + "datastore_search?resource_id=0591b8f6-fe54-437b-b72b-1aa2efd46e42"
            + "&limit=50&offset=0",
        () -> Aneel.listTariffFlags(1));
    DefaultHostTest.assertDefaultHost(
        ANEEL_DATASETS,
        host + "package_search?q=energia&rows=20&start=0",
        () -> Aneel.searchDatasets(new Aneel.AneelDatasetSearchQuery("energia", Optional.empty())));
  }
}
