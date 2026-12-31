package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.DefaultHostTest.assertDefaultHost;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

/** Isolated: the default host test replaces the shared client. */
@Isolated
class BndesTest {
  @Test
  void theBndesCallsUseTheBndesHost() {
    String host = "https://dadosabertos.bndes.gov.br";
    String searchBody =
        "{\"success\":true,\"result\":{\"count\":1,\"results\":[{\"id\":\"1\",\"name\":\"n\","
            + "\"title\":\"t\",\"notes\":null,\"url\":\"\",\"organization\":null,"
            + "\"metadata_modified\":null,\"num_resources\":0}]}}";
    String datasetBody =
        "{\"success\":true,\"result\":{\"id\":\"1\",\"name\":\"n\",\"title\":\"t\","
            + "\"notes\":null,\"url\":\"\",\"organization\":null,\"license_title\":null,"
            + "\"metadata_modified\":null,\"tags\":[],\"resources\":[]}}";
    assertDefaultHost(
        searchBody,
        host + "/api/3/action/package_search?q=exemplo&rows=20&start=0",
        () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("exemplo", null)));
    assertDefaultHost(
        datasetBody,
        host + "/api/3/action/package_show?id=exemplo",
        () -> Bndes.getDataset("exemplo"));
  }

  @Test
  void searchAndGetAndErrors() throws IOException {
    AtomicInteger status = new AtomicInteger(200);
    AtomicReference<String> body = new AtomicReference<>("{}");
    HttpServer server =
        HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    server.createContext(
        "/",
        ex -> {
          String text = body.get();
          byte[] bytes = (text == null ? "" : text).getBytes(StandardCharsets.UTF_8);
          ex.sendResponseHeaders(status.get(), bytes.length);
          ex.getResponseBody().write(bytes);
          ex.close();
        });
    server.start();
    try {
      ClientOptions opts =
          ClientOptions.builder()
              .baseUrl("http://127.0.0.1:" + server.getAddress().getPort())
              .build();
      body.set(
          "{\"success\":true,\"result\":{\"count\":21,\"results\":[{\"id\":\"1\",\"name\":\"n\","
              + "\"title\":\"t\",\"notes\":null,\"url\":\"\",\"organization\":null,"
              + "\"metadata_modified\":null,\"num_resources\":0}]}}");
      var page = Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("ação b", null), opts);
      assertTrue(page.hasMore());
      assertTrue(page.items().get(0).link().isEmpty());

      status.set(404);
      body.set("{}");
      assertEquals(
          ApiErrorKind.NOT_FOUND,
          assertThrows(
                  BrasilInterfaceApiException.class,
                  () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("a", 1L), opts))
              .getKind());
      assertTrue(Bndes.getDataset("missing", opts).isEmpty());

      status.set(200);
      body.set(
          "{\"success\":true,\"result\":{\"id\":\"1\",\"name\":\"n\",\"title\":\"t\","
              + "\"notes\":\"d\","
              + "\"url\":\"https://x\",\"organization\":{\"title\":\"BNDES\"},"
              + "\"license_title\":\"ODbL\","
              + "\"metadata_modified\":\"2026-01-01\",\"tags\":[{\"name\":\"tag\"}],"
              + "\"resources\":[{\"id\":\"r1\",\"name\":\"CSV\",\"format\":\"CSV\",\"url\":\"\","
              + "\"description\":null,\"size\":null,\"last_modified\":null}]}}");
      var ds = Bndes.getDataset("n", opts);
      assertTrue(ds.isPresent());
      assertEquals("BNDES", ds.get().organization().orElse(""));
      assertTrue(ds.get().resources().get(0).resourceLink().isEmpty());

      for (String bad :
          new String[] {
            "[]",
            "{\"success\":false,\"result\":{}}",
            "{\"success\":true,\"result\":[]}",
            "{\"success\":true,\"result\":{\"count\":null,\"results\":[]}}"
          }) {
        body.set(bad);
        assertEquals(
            ApiErrorKind.UPSTREAM,
            assertThrows(
                    BrasilInterfaceApiException.class,
                    () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("a", null), opts))
                .getKind());
      }

      assertThrows(
          BrasilInterfaceApiException.class,
          () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("", null)));
      assertThrows(BrasilInterfaceApiException.class, () -> Bndes.getDataset(""));
      assertThrows(BrasilInterfaceApiException.class, () -> Bndes.searchDatasets(null, opts));
      assertThrows(BrasilInterfaceApiException.class, () -> Bndes.getDataset(null, opts));
      assertThrows(
          BrasilInterfaceApiException.class,
          () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("", null), opts));
      assertThrows(
          BrasilInterfaceApiException.class,
          () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("a", 0L), opts));
      assertThrows(
          BrasilInterfaceApiException.class,
          () -> Bndes.searchDatasets(new Bndes.BndesDatasetSearchQuery("a\uD800", null), opts));
      assertThrows(BrasilInterfaceApiException.class, () -> Bndes.getDataset("a\uD800", opts));
      assertThrows(
          BrasilInterfaceApiException.class, () -> Bndes.getDataset("x".repeat(257), opts));
    } finally {
      server.stop(0);
    }
  }
}
