package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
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
    expectRule("siconfi.R4", () -> Siconfi.getRreo(0, 1, 35));
    expectRule(
        "siconfi.R7",
        () ->
            Siconfi.getRreo(2024, 1, 35, GetRreoOptions.builder().annex("a".repeat(257)).build()));
    expectRule(
        "siconfi.R7",
        () -> Siconfi.getRreo(2024, 1, 35, GetRreoOptions.builder().annex("a\uD800").build()));
    expectRule(
        "siconfi.R7",
        () -> Siconfi.getRreo(2024, 1, 35, GetRreoOptions.builder().annex("   ").build()));
    expectRule("siconfi.R5", () -> Siconfi.getRgf(0, 1, 35, "E"));
    expectRule("siconfi.R5", () -> Siconfi.getRgf(2024, 1, 35, "E".repeat(257)));
    expectRule("siconfi.R5", () -> Siconfi.getRgf(2024, 1, 35, null));
    expectRule("siconfi.R5", () -> Siconfi.getRgf(2024, 1, 35, "E\uD800"));
    expectRule("siconfi.R5", () -> Siconfi.getRgf(2024, 1, 35, "EE"));
    expectRule(
        "siconfi.R5",
        () ->
            Siconfi.getRgf(
                2024,
                3,
                35,
                "E",
                GetRgfOptions.builder().periodicity(Periodicity.SEMESTRAL).build()));
    expectRule("siconfi.R6", () -> Siconfi.getDca(0, 35));
    expectRule(
        "siconfi.R7", () -> Siconfi.getDca(2023, 35, GetDcaOptions.builder().annex("").build()));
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
              2024,
              1,
              35,
              GetRreoOptions.builder()
                  .clientOptions(at(s))
                  .statementType(StatementType.SIMPLIFIED)
                  .annex("RREO-Anexo 01 é")
                  .build());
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
              2024,
              1,
              4305371,
              "e",
              GetRgfOptions.builder()
                  .clientOptions(at(s))
                  .periodicity(Periodicity.SEMESTRAL)
                  .statementType(StatementType.SIMPLIFIED)
                  .annex("RGF-Anexo 01")
                  .build());
      assertEquals(1, rows.size());
    }
    String dcaBody =
        "{\"items\":[{\"exercicio\":2023,\"instituicao\":\"SP\",\"cod_ibge\":35,\"uf\":\"SP\","
            + "\"anexo\":\"DCA-Anexo I-AB\",\"rotulo\":\"L\",\"coluna\":\"C\",\"cod_conta\":\"A\","
            + "\"conta\":\"D\",\"valor\":0,\"populacao\":1}],\"hasMore\":false}";
    try (LocalServer s = new LocalServer(LocalServer.reply(ok(dcaBody)))) {
      var rows =
          Siconfi.getDca(
              2023,
              35,
              GetDcaOptions.builder().clientOptions(at(s)).annex("DCA-Anexo I-AB!").build());
      assertEquals(1, rows.size());
      assertTrue(s.requestLines().get(0).contains("no_anexo=DCA-Anexo%20I-AB%21"));
    }
    // Exercise Options builder setters.
    var co =
        ClientOptions.builder()
            .baseUrl("http://127.0.0.1:1")
            .timeout(Duration.ofSeconds(1))
            .userAgent("u")
            .build();
    var rreoOpts = GetRreoOptions.builder().clientOptions(co).build();
    var rgfOpts = GetRgfOptions.builder().clientOptions(co).build();
    var dcaOpts = GetDcaOptions.builder().clientOptions(co).build();
    assertEquals("u", rreoOpts.clientOptions().userAgent());
    assertEquals("u", rgfOpts.clientOptions().userAgent());
    assertEquals("u", dcaOpts.clientOptions().userAgent());
  }
}
