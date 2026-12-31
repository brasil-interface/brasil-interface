package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.time.Duration;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.function.Executable;
import org.junit.jupiter.api.parallel.Isolated;

/** Camara edge cases and default-option overloads not reached by recorded fixtures. */
@Isolated
class CamaraTest {
  private static final String DEPUTY =
      "{\"dados\":{\"id\":220538,\"nomeCivil\":\"Nome\","
          + "\"ultimoStatus\":{\"nome\":\"Dep\",\"siglaPartido\":\"PT\",\"siglaUf\":\"RR\","
          + "\"idLegislatura\":57,\"situacao\":\"Exercicio\",\"urlFoto\":null,"
          + "\"email\":\"dep@camara.leg.br\",\"gabinete\":null},"
          + "\"escolaridade\":null,\"ufNascimento\":null,\"municipioNascimento\":null,"
          + "\"urlWebsite\":null}}";

  private static final String DEPUTY_NO_EMAIL =
      "{\"dados\":{\"id\":220538,\"nomeCivil\":\"Nome\","
          + "\"ultimoStatus\":{\"nome\":\"Dep\",\"siglaPartido\":\"PT\",\"siglaUf\":\"RR\","
          + "\"idLegislatura\":57,\"situacao\":\"Exercicio\",\"urlFoto\":null,"
          + "\"email\":null,\"gabinete\":null},"
          + "\"escolaridade\":null,\"ufNascimento\":null,\"municipioNascimento\":null,"
          + "\"urlWebsite\":null}}";

  private static final String BILL =
      "{\"dados\":{\"id\":2196833,\"siglaTipo\":\"PEC\",\"codTipo\":136,\"numero\":45,"
          + "\"ano\":2019,\"ementa\":\"Ementa\",\"dataApresentacao\":null,"
          + "\"descricaoTipo\":null,\"ementaDetalhada\":null,\"keywords\":null,"
          + "\"statusProposicao\":null,\"urlInteiroTeor\":null}}";

  private static ClientOptions at(LocalServer server) {
    return ClientOptions.builder().baseUrl(server.url()).timeout(Duration.ofSeconds(2)).build();
  }

  private static String ok(String body) {
    return "HTTP/1.1 200 OK\r\nContent-Length: " + body.length() + "\r\n\r\n" + body;
  }

  private static void assertKind(ApiErrorKind kind, Executable call) {
    BrasilInterfaceApiException error = assertThrows(BrasilInterfaceApiException.class, call);
    assertEquals(kind, error.getKind());
  }

  @Test
  void defaultOverloadsUseTheDefaultHost() {
    try (DefaultHostTest.Canned canned =
        new DefaultHostTest.Canned("{\"dados\":[],\"links\":[]}").install()) {
      assertTrue(Camara.listDeputies("RR").isEmpty());
      assertTrue(Camara.listBills("PEC", 2023, 1L).items().isEmpty());
      assertFalse(canned.uris.isEmpty());
    }
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned(DEPUTY).install()) {
      assertTrue(Camara.getDeputy(220538L).isPresent());
      assertFalse(canned.uris.isEmpty());
    }
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned(BILL).install()) {
      assertTrue(Camara.getBill(2196833L).isPresent());
      assertFalse(canned.uris.isEmpty());
    }
  }

  @Test
  void defaultOverloadsAndBillTypeChecksRejectBadArguments() {
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.listDeputies("XX"));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.getDeputy(0L));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.getDeputy(9_007_199_254_740_992L));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.listBills("x".repeat(257), 2023, 1L));
    assertKind(ApiErrorKind.INVALID_INPUT, () -> Camara.listBills(null, 2023, 1L));
    assertKind(ApiErrorKind.INVALID_INPUT, () -> Camara.listBills("PL\uD800", 2023, 1L));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.listBills("ıſ", 2023, 1L));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.listBills("PL", 2024, 0L));
    assertKind(ApiErrorKind.INVALID_ARGUMENT, () -> Camara.getBill(0L));
  }

  @Test
  void handlesDirectEmailNullCabinetAndNullBillStatus() throws Exception {
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(DEPUTY)))) {
      Camara.Deputy deputy = Camara.getDeputy(220538L, at(server)).orElseThrow();
      assertEquals(Optional.of("dep@camara.leg.br"), deputy.email());
    }
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(DEPUTY_NO_EMAIL)))) {
      Camara.Deputy deputy = Camara.getDeputy(220538L, at(server)).orElseThrow();
      assertTrue(deputy.email().isEmpty());
    }
    try (LocalServer server = new LocalServer(LocalServer.reply(ok(BILL)))) {
      Camara.Bill bill = Camara.getBill(2196833L, at(server)).orElseThrow();
      assertTrue(bill.status().isEmpty());
      assertTrue(bill.statusBody().isEmpty());
    }
  }

  @Test
  void rejectsMissingOrOutOfRangeIdsAsUpstream() throws Exception {
    String[] bodies = {
      "{\"dados\":[{\"id\":null,\"nome\":\"A\",\"siglaPartido\":\"PT\",\"siglaUf\":\"RR\","
          + "\"idLegislatura\":57,\"urlFoto\":null,\"email\":null}]}",
      "{\"dados\":[{\"id\":0,\"nome\":\"A\",\"siglaPartido\":\"PT\",\"siglaUf\":\"RR\","
          + "\"idLegislatura\":57,\"urlFoto\":null,\"email\":null}]}",
      "{\"dados\":[{\"id\":9007199254740992,\"nome\":\"A\",\"siglaPartido\":\"PT\","
          + "\"siglaUf\":\"RR\",\"idLegislatura\":57,\"urlFoto\":null,\"email\":null}]}",
    };
    for (String body : bodies) {
      try (LocalServer server = new LocalServer(LocalServer.reply(ok(body)))) {
        assertKind(ApiErrorKind.UPSTREAM, () -> Camara.listDeputies("RR", at(server)));
      }
    }
  }
}
