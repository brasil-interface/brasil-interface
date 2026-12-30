package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;

/** SICONFI validation, option, pagination and shape tests. */
class SiconfiTest {
  private static String ok(String body) {
    return "HTTP/1.1 200 OK\r\nContent-Length: " + body.length() + "\r\n\r\n" + body;
  }

  private static void expectRule(String rule, Executable call) {
    BrasilInterfaceApiException err = assertThrows(BrasilInterfaceApiException.class, call);
    assertEquals(rule, err.getRule());
  }

  private static ClientOptions at(LocalServer server) {
    return ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
  }

  @Test
  void validationAndOptionErrorsFailBeforeAnyRequest() {
    expectRule(
        "siconfi.R4",
        () -> Siconfi.getRreo(new Siconfi.RreoQuery(0, 1, 35, Optional.empty(), Optional.empty())));
    expectRule(
        "siconfi.R7",
        () ->
            Siconfi.getRreo(
                new Siconfi.RreoQuery(
                    2024, 1, 35, Optional.empty(), Optional.of("a".repeat(257)))));
    expectRule(
        "siconfi.R7",
        () ->
            Siconfi.getRreo(
                new Siconfi.RreoQuery(2024, 1, 35, Optional.empty(), Optional.of("a\uD800"))));
    expectRule(
        "siconfi.R7",
        () ->
            Siconfi.getRreo(
                new Siconfi.RreoQuery(2024, 1, 35, Optional.empty(), Optional.of("   "))));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                new Siconfi.RgfQuery(
                    0, 1, 35, "E", Optional.empty(), Optional.empty(), Optional.empty())));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                new Siconfi.RgfQuery(
                    2024,
                    1,
                    35,
                    "E".repeat(257),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty())));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                new Siconfi.RgfQuery(
                    2024, 1, 35, null, Optional.empty(), Optional.empty(), Optional.empty())));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                new Siconfi.RgfQuery(
                    2024,
                    1,
                    35,
                    "E\uD800",
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty())));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                new Siconfi.RgfQuery(
                    2024, 1, 35, "EE", Optional.empty(), Optional.empty(), Optional.empty())));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                new Siconfi.RgfQuery(
                    2024,
                    3,
                    35,
                    "E",
                    Optional.of(Periodicity.SEMESTRAL),
                    Optional.empty(),
                    Optional.empty())));
    expectRule("siconfi.R6", () -> Siconfi.getDca(new Siconfi.DcaQuery(0, 35, Optional.empty())));
    expectRule("siconfi.R7", () -> Siconfi.getDca(new Siconfi.DcaQuery(2023, 35, Optional.of(""))));
  }

  @Test
  void paginationAnnexAndShapePathsAreEnforced() throws Exception {
    try (LocalServer s = new LocalServer(LocalServer.reply(ok("[]")))) {
      expectRule("siconfi.R2", () -> Siconfi.listEntities(at(s)));
    }
    try (LocalServer s =
        new LocalServer(LocalServer.reply(ok("{\"items\":[],\"hasMore\":\"yes\"}")))) {
      expectRule("siconfi.R2", () -> Siconfi.listEntities(at(s)));
    }
    try (LocalServer s = new LocalServer(LocalServer.reply(ok("{\"hasMore\":false}")))) {
      expectRule("siconfi.R2", () -> Siconfi.listEntities(at(s)));
    }
    try (LocalServer s =
        new LocalServer(LocalServer.reply(ok("{\"items\":[],\"hasMore\":true}")))) {
      expectRule("siconfi.R2", () -> Siconfi.listEntities(at(s)));
    }
    LocalServer.Script[] loop = new LocalServer.Script[20];
    java.util.Arrays.fill(loop, LocalServer.reply(ok("{\"items\":[{}],\"hasMore\":true}")));
    try (LocalServer s = new LocalServer(loop)) {
      expectRule("siconfi.R2", () -> Siconfi.listEntities(at(s)));
    }
    String badCap =
        "{\"items\":[{\"cod_ibge\":1,\"ente\":\"U\",\"capital\":\"9\",\"regiao\":\"BR\","
            + "\"uf\":null,\"esfera\":\"U\",\"exercicio\":2024,\"populacao\":1,"
            + "\"cnpj\":\"00000000000100\"}],\"hasMore\":false}";
    try (LocalServer s = new LocalServer(LocalServer.reply(ok(badCap)))) {
      expectRule("siconfi.R3", () -> Siconfi.listEntities(at(s)));
    }
    String badCount =
        "{\"items\":[{\"cod_ibge\":\"x\",\"ente\":\"U\",\"capital\":\"0\",\"regiao\":\"BR\","
            + "\"uf\":null,\"esfera\":\"U\",\"exercicio\":2024,\"populacao\":1,"
            + "\"cnpj\":\"00000000000100\"}],\"hasMore\":false}";
    try (LocalServer s = new LocalServer(LocalServer.reply(ok(badCount)))) {
      expectRule("C-ERR-2", () -> Siconfi.listEntities(at(s)));
    }
    String rreoBody =
        "{\"items\":[{\"exercicio\":2024,\"demonstrativo\":\"RREO Simplificado\",\"periodo\":1,"
            + "\"periodicidade\":\"B\",\"instituicao\":\"SP\",\"cod_ibge\":35,\"uf\":\"SP\","
            + "\"populacao\":1,\"anexo\":\"RREO-Anexo 01\",\"esfera\":\"E\",\"rotulo\":\"L\","
            + "\"coluna\":\"C\",\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":10}],"
            + "\"hasMore\":false}";
    try (LocalServer s = new LocalServer(LocalServer.reply(ok(rreoBody)))) {
      var rows =
          Siconfi.getRreo(
              new Siconfi.RreoQuery(
                  2024,
                  1,
                  35,
                  Optional.of(StatementType.SIMPLIFIED),
                  Optional.of("RREO-Anexo 01 é")),
              at(s));
      assertEquals(1, rows.size());
      assertTrue(s.requestLines().get(0).contains("no_anexo=RREO-Anexo%2001"));
    }
    String rgfBody =
        "{\"items\":[{\"exercicio\":2024,\"periodo\":1,\"periodicidade\":\"S\","
            + "\"instituicao\":\"C\",\"cod_ibge\":4305371,\"uf\":\"RS\",\"co_poder\":\"E\","
            + "\"populacao\":1,"
            + "\"anexo\":\"RGF-Anexo 01\",\"esfera\":\"M\",\"rotulo\":\"L\",\"coluna\":\"C\","
            + "\"cod_conta\":\"A\",\"conta\":\"D\",\"valor\":-1.5}],"
            + "\"hasMore\":false}";
    try (LocalServer s = new LocalServer(LocalServer.reply(ok(rgfBody)))) {
      var rows =
          Siconfi.getRgf(
              new Siconfi.RgfQuery(
                  2024,
                  1,
                  4305371,
                  "e",
                  Optional.of(Periodicity.SEMESTRAL),
                  Optional.of(StatementType.SIMPLIFIED),
                  Optional.of("RGF-Anexo 01")),
              at(s));
      assertEquals(1, rows.size());
    }
    String dcaBody =
        "{\"items\":[{\"exercicio\":2023,\"instituicao\":\"SP\",\"cod_ibge\":35,\"uf\":\"SP\","
            + "\"anexo\":\"DCA-Anexo I-AB\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\","
            + "\"conta\":\"D\",\"valor\":0,\"populacao\":1}],\"hasMore\":false}";
    try (LocalServer s = new LocalServer(LocalServer.reply(ok(dcaBody)))) {
      var rows =
          Siconfi.getDca(
              new Siconfi.DcaQuery(2023, 35, Optional.of("DCA-Anexo I-AB!")), at(s));
      assertEquals(1, rows.size());
      assertTrue(s.requestLines().get(0).contains("no_anexo=DCA-Anexo%20I-AB%21"));
    }
  }
}
