package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.DefaultHostTest.assertDefaultHost;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

/** Isolated: the default host test replaces the shared client. */
@Isolated
class PncpTest {
  private static final String SAMPLE_TENDER =
      """
      {
        "numeroControlePNCP": "11222333000181-1-000001/2026",
        "numeroCompra": "PE-001",
        "anoCompra": 2026,
        "processo": "PROC-001/2026",
        "situacaoCompraNome": "Divulgada no PNCP",
        "orgaoEntidade": {"cnpj": "11222333000181", "razaoSocial": "PREFEITURA EXEMPLO"},
        "unidadeOrgao": {
          "municipioNome": "Vila Exemplo",
          "nomeUnidade": "SECRETARIA EXEMPLO",
          "ufSigla": "SP"
        },
        "modalidadeId": 6,
        "modalidadeNome": "Pregão - Eletrônico",
        "objetoCompra": "Material.",
        "valorTotalEstimado": 125.50,
        "dataPublicacaoPncp": "2026-12-01T09:00:00"
      }
      """;

  private static ClientOptions serve(int status, String body) throws IOException {
    HttpServer server =
        HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
    byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
    server.createContext(
        "/",
        exchange -> {
          exchange.sendResponseHeaders(status, status == 204 ? -1 : bytes.length);
          if (status != 204) {
            exchange.getResponseBody().write(bytes);
          }
          exchange.close();
        });
    server.start();
    return ClientOptions.builder()
        .baseUrl("http://127.0.0.1:" + server.getAddress().getPort())
        .build();
  }

  @Test
  void thePncpRoutesUseThePncpHost() {
    var query = new Pncp.TenderQuery("2026-12-01", "2026-12-02", 6, Optional.empty());
    assertDefaultHost(
        "{\"data\":[],\"paginasRestantes\":0}",
        "https://pncp.gov.br/api/consulta/v1/contratacoes/publicacao"
            + "?dataInicial=20261201&dataFinal=20261202&codigoModalidadeContratacao=6"
            + "&pagina=1&tamanhoPagina=10",
        () -> Pncp.listTenders(query));
    assertDefaultHost(
        "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\","
            + "\"statusAtivo\":true,\"validado\":false}",
        "https://pncp.gov.br/api/pncp/v1/orgaos/11222333000181",
        () -> Pncp.getOrgan("11222333000181"));
  }

  @Test
  void validatesTenderQueryBeforeRequesting() {
    var nullQuery = assertThrows(BrasilInterfaceApiException.class, () -> Pncp.listTenders(null));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, nullQuery.getKind());

    var nullDate =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> Pncp.listTenders(new Pncp.TenderQuery(null, "2026-12-02", 6, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, nullDate.getKind());

    var badDate =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Pncp.listTenders(
                    new Pncp.TenderQuery("2026-02-30", "2026-03-01", 6, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_INPUT, badDate.getKind());

    var badFormat =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> Pncp.listTenders(new Pncp.TenderQuery("bad", "2026-03-01", 6, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_INPUT, badFormat.getKind());

    var inverted =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Pncp.listTenders(
                    new Pncp.TenderQuery("2026-12-05", "2026-12-01", 6, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, inverted.getKind());

    var badMod =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Pncp.listTenders(
                    new Pncp.TenderQuery("2026-12-01", "2026-12-02", 0, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, badMod.getKind());

    var highMod =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Pncp.listTenders(
                    new Pncp.TenderQuery("2026-12-01", "2026-12-02", 10000, Optional.empty())));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, highMod.getKind());

    var badPage =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Pncp.listTenders(
                    new Pncp.TenderQuery("2026-12-01", "2026-12-02", 6, Optional.of(0L))));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, badPage.getKind());

    var highPage =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                Pncp.listTenders(
                    new Pncp.TenderQuery(
                        "2026-12-01", "2026-12-02", 6, Optional.of(9_007_199_254_740_992L))));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, highPage.getKind());
  }

  @Test
  void handlesRepliesAndErrorsForListTenders() throws IOException {
    var query = new Pncp.TenderQuery("2026-12-01", "2026-12-02", 6, Optional.empty());
    var empty = Pncp.listTenders(query, serve(204, ""));
    assertTrue(empty.items().isEmpty());
    assertFalse(empty.hasMore());

    var page =
        Pncp.listTenders(
            query,
            serve(200, "{\"data\":[" + SAMPLE_TENDER + "],\"numeroPagina\":1,\"totalPaginas\":2}"));
    assertTrue(page.hasMore());
    assertEquals("125.5", page.items().getFirst().estimatedTotal().orElseThrow());

    var last =
        Pncp.listTenders(
            query,
            serve(200, "{\"data\":[" + SAMPLE_TENDER + "],\"numeroPagina\":2,\"totalPaginas\":2}"));
    assertFalse(last.hasMore());

    var notFound =
        assertThrows(
            BrasilInterfaceApiException.class, () -> Pncp.listTenders(query, serve(404, "{}")));
    assertEquals(ApiErrorKind.NOT_FOUND, notFound.getKind());

    var badBody =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> Pncp.listTenders(query, serve(200, "{\"data\":[" + SAMPLE_TENDER + "]}")));
    assertEquals(ApiErrorKind.UPSTREAM, badBody.getKind());

    String[] badReplies = {
      "not-json",
      "{\"data\":[\"bad\"],\"paginasRestantes\":0}",
      "{\"data\":[" + SAMPLE_TENDER + "],\"numeroPagina\":1}",
      "{\"data\":["
          + SAMPLE_TENDER.replace("\"anoCompra\": 2026", "\"anoCompra\": \"bad\"")
          + "],\"paginasRestantes\":0}",
      "{\"data\":["
          + SAMPLE_TENDER.replace("\"anoCompra\": 2026", "\"anoCompra\": 1.5")
          + "],\"paginasRestantes\":0}",
      "{\"data\":["
          + SAMPLE_TENDER.replace("\"anoCompra\": 2026", "\"anoCompra\": 12345678901234567")
          + "],\"paginasRestantes\":0}",
      "{\"data\":["
          + SAMPLE_TENDER.replace("\"anoCompra\": 2026", "\"anoCompra\": 9007199254740993")
          + "],\"paginasRestantes\":0}",
    };
    for (String reply : badReplies) {
      assertEquals(
          ApiErrorKind.UPSTREAM,
          assertThrows(
                  BrasilInterfaceApiException.class,
                  () -> Pncp.listTenders(query, serve(200, reply)))
              .getKind());
    }
    var emptyPage =
        Pncp.listTenders(
            new Pncp.TenderQuery("2026-12-01", "2026-12-02", 6, Optional.empty()), serve(204, ""));
    assertTrue(emptyPage.items().isEmpty());
  }

  @Test
  void handlesOrganValidationRepliesAndErrors() throws IOException {
    assertEquals(
        ApiErrorKind.INVALID_ARGUMENT,
        assertThrows(BrasilInterfaceApiException.class, () -> Pncp.getOrgan("1".repeat(257)))
            .getKind());
    assertEquals(
        ApiErrorKind.INVALID_INPUT,
        assertThrows(BrasilInterfaceApiException.class, () -> Pncp.getOrgan(null)).getKind());
    assertEquals(
        ApiErrorKind.INVALID_INPUT,
        assertThrows(BrasilInterfaceApiException.class, () -> Pncp.getOrgan("\uD800")).getKind());
    assertEquals(
        ApiErrorKind.INVALID_ARGUMENT,
        assertThrows(BrasilInterfaceApiException.class, () -> Pncp.getOrgan("123")).getKind());

    assertTrue(Pncp.getOrgan("11444777000161", serve(404, "{}")).isEmpty());
    assertEquals(
        ApiErrorKind.INVALID_INPUT,
        assertThrows(
                BrasilInterfaceApiException.class,
                () -> Pncp.getOrgan("00000000000000", serve(400, "{}")))
            .getKind());
    assertEquals(
        ApiErrorKind.UPSTREAM,
        assertThrows(
                BrasilInterfaceApiException.class,
                () -> Pncp.getOrgan("11222333000181", serve(200, "not-json")))
            .getKind());
    assertEquals(
        ApiErrorKind.UPSTREAM,
        assertThrows(
                BrasilInterfaceApiException.class,
                () ->
                    Pncp.getOrgan(
                        "11222333000181",
                        serve(
                            200,
                            "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\","
                                + "\"statusAtivo\":\"yes\",\"validado\":true}")))
            .getKind());

    var organ =
        Pncp.getOrgan(
                " 11.222.333/0001-81 ",
                serve(
                    200,
                    "{\"cnpj\":\"11222333000181\",\"razaoSocial\":\"EXEMPLO\","
                        + "\"statusAtivo\":true,\"validado\":false}"))
            .orElseThrow();
    assertTrue(organ.active());
    assertFalse(organ.validated());
  }
}
