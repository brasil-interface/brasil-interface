package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;

final class IbgeSidraTest {
  private static final String HEADER =
      "{\"NC\":\"Nível Territorial (Código)\",\"NN\":\"Nível Territorial\",\"V\":\"Valor\","
          + "\"D1C\":\"Brasil (Código)\",\"D1N\":\"Brasil\",\"D2C\":\"Variável (Código)\","
          + "\"D2N\":\"Variável\",\"D3C\":\"Ano (Código)\",\"D3N\":\"Ano\"}";
  private static final String DIMS =
      "\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\","
          + "\"D3C\":\"2023\",\"D3N\":\"2023\"";

  private static IbgeSidra.SidraQuery valid() {
    return new IbgeSidra.SidraQuery("1612", "1", "all", "214", "2023", Optional.empty());
  }

  private static HttpServer serve(int status, String body) throws IOException {
    HttpServer server =
        HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
    server.createContext(
        "/",
        ex -> {
          ex.sendResponseHeaders(status, bytes.length);
          ex.getResponseBody().write(bytes);
          ex.close();
        });
    server.start();
    return server;
  }

  @Test
  void validatesQuery() {
    assertEquals(
        ApiErrorKind.INVALID_ARGUMENT,
        assertThrows(BrasilInterfaceApiException.class, () -> IbgeSidra.query(null)).getKind());
    List<IbgeSidra.SidraClassificationFilter> tooMany = new ArrayList<>();
    for (int i = 1; i <= 11; i++) {
      tooMany.add(new IbgeSidra.SidraClassificationFilter(String.valueOf(i), "all"));
    }
    List<IbgeSidra.SidraQuery> bad = new ArrayList<>();
    Collections.addAll(
        bad,
        new IbgeSidra.SidraQuery(null, "1", "all", "214", "2023", Optional.empty()),
        new IbgeSidra.SidraQuery("\ud800", "1", "all", "214", "2023", Optional.empty()),
        new IbgeSidra.SidraQuery("1".repeat(257), "1", "all", "214", "2023", Optional.empty()),
        new IbgeSidra.SidraQuery("  ", "1", "all", "214", "2023", Optional.empty()),
        new IbgeSidra.SidraQuery("abc", "1", "all", "214", "2023", Optional.empty()),
        new IbgeSidra.SidraQuery("1612", "1", "all", "214", "2023", Optional.of(tooMany)),
        new IbgeSidra.SidraQuery(
            "1612",
            "1",
            "all",
            "214",
            "2023",
            Optional.of(List.of(new IbgeSidra.SidraClassificationFilter("x", "all")))));
    bad.add(
        new IbgeSidra.SidraQuery(
            "1612", "1", "all", "214", "2023", Optional.of(Collections.singletonList(null))));
    for (IbgeSidra.SidraQuery q : bad) {
      assertEquals(
          ApiErrorKind.INVALID_ARGUMENT,
          assertThrows(BrasilInterfaceApiException.class, () -> IbgeSidra.query(q)).getKind());
    }
  }

  @Test
  void handlesBadBodiesAndStatuses() throws IOException {
    List<String> badBodies =
        List.of(
            "{}",
            "[]",
            "[1]",
            "[{\"NC\":\"bad\",\"V\":\"Valor\"}]",
            "[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"bad\"}]",
            "[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"Valor\",\"D4N\":123}]",
            "[" + HEADER + ",1]",
            "[" + HEADER + ",{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"a\"," + DIMS + "}]",
            "[" + HEADER + ",{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"AB\"," + DIMS + "}]",
            "[" + HEADER + ",{\"NC\":1,\"NN\":\"B\",\"V\":\"1\"," + DIMS + "}]",
            "[" + HEADER + ",{\"NC\":\"1\",\"NN\":\"B\",\"MC\":1,\"V\":\"1\"," + DIMS + "}]");
    for (String body : badBodies) {
      HttpServer srv = serve(200, body);
      try {
        ClientOptions opts =
            ClientOptions.builder()
                .baseUrl("http://127.0.0.1:" + srv.getAddress().getPort())
                .build();
        assertEquals(
            ApiErrorKind.UPSTREAM,
            assertThrows(BrasilInterfaceApiException.class, () -> IbgeSidra.query(valid(), opts))
                .getKind());
      } finally {
        srv.stop(0);
      }
    }

    String multi =
        "[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"Valor\","
            + "\"D10N\":\"Dez\",\"D4N\":\"Sexo\"},"
            + "{\"NC\":\"1\",\"NN\":\"B\",\"MC\":null,\"MN\":\"\",\"V\":\"10.00\","
            + DIMS
            + ",\"D4C\":\"4\",\"D4N\":\"Homens\",\"D10C\":\"1\",\"D10N\":\"Um\"}]";
    HttpServer okSrv = serve(200, multi);
    try {
      ClientOptions opts =
          ClientOptions.builder()
              .baseUrl("http://127.0.0.1:" + okSrv.getAddress().getPort())
              .build();
      List<IbgeSidra.SidraValue> rows = IbgeSidra.query(valid(), opts);
      assertTrue(rows.get(0).unitCode().isEmpty());
      assertTrue(rows.get(0).unitName().isEmpty());
      assertEquals("Sexo", rows.get(0).classifications().get(0).classification());
      assertEquals("Dez", rows.get(0).classifications().get(1).classification());
    } finally {
      okSrv.stop(0);
    }

    HttpServer s400 = serve(400, "Tabela 999999: Tabela inválida");
    try {
      ClientOptions opts =
          ClientOptions.builder()
              .baseUrl("http://127.0.0.1:" + s400.getAddress().getPort())
              .build();
      assertEquals(
          ApiErrorKind.INVALID_INPUT,
          assertThrows(BrasilInterfaceApiException.class, () -> IbgeSidra.query(valid(), opts))
              .getKind());
    } finally {
      s400.stop(0);
    }

    HttpServer s404 = serve(404, "missing");
    try {
      ClientOptions opts =
          ClientOptions.builder()
              .baseUrl("http://127.0.0.1:" + s404.getAddress().getPort())
              .build();
      assertEquals(
          ApiErrorKind.NOT_FOUND,
          assertThrows(BrasilInterfaceApiException.class, () -> IbgeSidra.query(valid(), opts))
              .getKind());
    } finally {
      s404.stop(0);
    }
  }

  @Test
  void queriesDefaultHost() {
    String body = "[" + HEADER + ",{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"10.00\"," + DIMS + "}]";
    try (var canned = new DefaultHostTest.Canned(body).install()) {
      List<IbgeSidra.SidraValue> rows = IbgeSidra.query(valid());
      assertEquals("10.00", rows.get(0).value().orElseThrow());
      assertEquals(
          "https://apisidra.ibge.gov.br/values/t/1612/n1/all/v/214/p/2023",
          canned.uris.get(0).toString());
    }
  }
}
