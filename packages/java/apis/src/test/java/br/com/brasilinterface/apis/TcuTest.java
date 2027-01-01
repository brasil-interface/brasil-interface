package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.time.Duration;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

/** TCU Open Data reads against a loopback server: rulings, debarred companies, and shapes. */
class TcuTest {
  private static final String RULINGS_LINE =
      "GET /api/acordao/recupera-acordaos?inicio=0&quantidade=2 HTTP/1.1";
  private static final String DEBARRED_LINE = "POST /api/publico/responsaveis-inidoneos HTTP/1.1";
  private static final String RULING_ROW =
      "{\"key\":\"ACORDAO-COMPLETO-0000001\",\"tipo\":\"ACÓRDÃO\",\"anoAcordao\":\"2025\","
          + "\"titulo\":\"Acórdão 1/2025\",\"numeroAcordao\":\"1\",\"numeroAta\":null,"
          + "\"colegiado\":\"Plenário\",\"dataSessao\":\"01/02/2025\","
          + "\"relator\":\"Relator Exemplo\",\"situacao\":\"OFICIALIZADO\","
          + "\"sumario\":\"Resumo exemplo\",\"urlArquivo\":null,"
          + "\"urlArquivoPdf\":\"https://example.test/a.pdf\","
          + "\"urlAcordao\":\"https://example.test/a\"}";
  private static final String DEBARRED_ROW =
      "{\"numeroProcessoFormatado\":\"000.001/2025-0\",\"nome\":\"EMPRESA EXEMPLO LTDA\","
          + "\"tipoRegistro\":\"CNPJ\",\"numeroRegistro\":\"00.000.000/0001-91\","
          + "\"municipio\":\"BRASILIA\",\"uf\":\"DF\",\"numeroAcordaoFormatado\":\"1/2025\","
          + "\"dataAcordao\":\"01/02/2025\",\"dataTransitoEmJulgado\":\"02/03/2025\","
          + "\"dataFinalSancao\":\"03/04/2030\","
          + "\"linkDeliberacoesProcesso\":\"https://example.test/d\","
          + "\"linkAcompanhamentoProcesso\":\"https://example.test/t\"}";

  private static ClientOptions at(LocalServer server) {
    return ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
  }

  private static String reply(int status, String body) {
    return "HTTP/1.1 "
        + status
        + " OK\r\nContent-Type: application/json\r\nContent-Length: "
        + body.getBytes(java.nio.charset.StandardCharsets.UTF_8).length
        + "\r\n\r\n"
        + body;
  }

  @Test
  void listRulingsReadsRowsAndMapsNullableFields() throws Exception {
    try (LocalServer server =
        new LocalServer(LocalServer.reply(reply(200, "[" + RULING_ROW + "]")))) {
      List<Tcu.Ruling> rows = Tcu.listRulings(0, 2, at(server));
      assertEquals(RULINGS_LINE, server.requestLines().get(0));
      assertEquals(1, rows.size());
      Tcu.Ruling r = rows.get(0);
      assertEquals("ACORDAO-COMPLETO-0000001", r.key());
      assertEquals("2025-02-01", r.sessionDate());
      assertEquals(Optional.empty(), r.minutesNumber());
      assertEquals(Optional.of("Resumo exemplo"), r.summary());
      assertEquals(Optional.empty(), r.file());
      assertEquals(Optional.of("https://example.test/a.pdf"), r.pdf());
      assertEquals(Optional.of("https://example.test/a"), r.link());
    }
  }

  @Test
  void listRulingsChecksArgumentsAndMapsErrors() throws Exception {
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Tcu.listRulings(-1, 1));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Tcu.listRulings(9_007_199_254_740_992L, 1));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Tcu.listRulings(0, 0));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Tcu.listRulings(0, 101));
    assertKind(
        ApiErrorKind.INVALID_ARGUMENT,
        () -> Tcu.listRulings(0, 1, ClientOptions.builder().timeout(Duration.ZERO).build()));

    try (LocalServer server = new LocalServer(LocalServer.reply(reply(404, "")))) {
      assertKind(ApiErrorKind.NOT_FOUND, () -> Tcu.listRulings(0, 2, at(server)));
    }
    String[] badBodies = {
      "{}",
      "fora do formato",
      "[" + RULING_ROW.replace("01/02/2025", "2025-02-01") + "]",
      "[" + RULING_ROW.replace("01/02/2025", "31/02/2025") + "]",
      "[" + RULING_ROW.replace("\"Resumo exemplo\"", "42") + "]",
    };
    for (String body : badBodies) {
      try (LocalServer server = new LocalServer(LocalServer.reply(reply(200, body)))) {
        assertKind(ApiErrorKind.UPSTREAM, () -> Tcu.listRulings(0, 2, at(server)));
      }
    }
  }

  @Test
  void failedPostWithNoSecretKeepsItsCause() throws Exception {
    try (LocalServer server = new LocalServer(LocalServer.reply("not http\r\n\r\n"))) {
      BrasilInterfaceApiException error =
          assertThrows(
              BrasilInterfaceApiException.class, () -> Tcu.listDebarredCompanies(at(server)));
      assertEquals(ApiErrorKind.NETWORK, error.getKind());
      assertNotNull(error.getCause());
    }
  }

  @Test
  void listDebarredCompaniesFiltersCnpjAndMapsErrors() throws Exception {
    String body = "[{\"tipoRegistro\":\"CPF\"}," + DEBARRED_ROW + "]";
    try (LocalServer server = new LocalServer(LocalServer.reply(reply(200, body)))) {
      List<Tcu.DebarredCompany> rows = Tcu.listDebarredCompanies(at(server));
      assertEquals(DEBARRED_LINE, server.requestLines().get(0));
      assertEquals(1, rows.size());
      Tcu.DebarredCompany c = rows.get(0);
      assertEquals("EMPRESA EXEMPLO LTDA", c.name());
      assertEquals(Optional.of("00.000.000/0001-91"), c.cnpj());
      assertEquals("2025-02-01", c.rulingDate());
      assertEquals("2025-03-02", c.finalJudgmentDate());
      assertEquals("2030-04-03", c.sanctionEndDate());
    }

    assertKind(
        ApiErrorKind.INVALID_ARGUMENT,
        () -> Tcu.listDebarredCompanies(ClientOptions.builder().timeout(Duration.ZERO).build()));

    try (LocalServer server = new LocalServer(LocalServer.reply(reply(404, "")))) {
      assertKind(ApiErrorKind.NOT_FOUND, () -> Tcu.listDebarredCompanies(at(server)));
    }
    try (LocalServer server = new LocalServer(LocalServer.reply(reply(429, "")))) {
      assertKind(ApiErrorKind.RATE_LIMITED, () -> Tcu.listDebarredCompanies(at(server)));
    }
    try (LocalServer server = new LocalServer(LocalServer.reply(reply(500, "")))) {
      assertKind(ApiErrorKind.UPSTREAM, () -> Tcu.listDebarredCompanies(at(server)));
    }
    String[] badBodies = {
      "{}",
      "[" + DEBARRED_ROW.replace("01/02/2025", "2025-02-01") + "]",
      "[{\"municipio\":\"BRASILIA\"}]",
    };
    for (String bad : badBodies) {
      try (LocalServer server = new LocalServer(LocalServer.reply(reply(200, bad)))) {
        assertKind(ApiErrorKind.UPSTREAM, () -> Tcu.listDebarredCompanies(at(server)));
      }
    }
  }

  private static void assertKind(ApiErrorKind kind, Executable call) {
    BrasilInterfaceApiException error = assertThrows(BrasilInterfaceApiException.class, call);
    assertEquals(kind, error.getKind());
  }
}
