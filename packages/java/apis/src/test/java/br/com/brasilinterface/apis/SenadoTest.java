package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.net.URI;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

/** Default-host overloads and invalid reply shapes for {@link Senado}. */
@Isolated
class SenadoTest {
  private static final String SENATOR_OBJ =
      "{\"IdentificacaoParlamentar\":{\"CodigoParlamentar\":\"5672\","
          + "\"NomeParlamentar\":\"Alan Rick\",\"NomeCompletoParlamentar\":\"Alan Rick Miranda\","
          + "\"SexoParlamentar\":\"Masculino\",\"UfParlamentar\":\"AC\","
          + "\"EmailParlamentar\":\"sen.alanrick@senado.leg.br\"}}";
  private static final String LIST_BODY =
      "{\"ListaParlamentarEmExercicio\":{\"Parlamentares\":{\"Parlamentar\":["
          + SENATOR_OBJ
          + "]}}}";
  private static final String SENATOR_BODY =
      "{\"DetalheParlamentar\":{\"Parlamentar\":" + SENATOR_OBJ + "}}";
  private static final String MATTER_BODY =
      "{\"DetalheMateria\":{\"Materia\":{\"IdentificacaoMateria\":{"
          + "\"CodigoMateria\":\"160000\",\"DescricaoIdentificacaoMateria\":\"PL 4507/2023\","
          + "\"SiglaSubtipoMateria\":\"PL\",\"DescricaoSubtipoMateria\":\"Projeto de Lei\","
          + "\"NumeroMateria\":\"04507\",\"AnoMateria\":\"2023\","
          + "\"IndicadorTramitando\":\"Sim\"}}}}";

  @Test
  void defaultOverloadsUseTheSenadoHost() {
    String host = "https://legis.senado.leg.br";
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned(LIST_BODY).install()) {
      assertEquals(1, Senado.listSenators().size());
      assertEquals(
          List.of(URI.create(host + "/dadosabertos/senador/lista/atual.json")), canned.uris);
    }
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned(SENATOR_BODY).install()) {
      assertTrue(Senado.getSenator(5672).isPresent());
      assertEquals(List.of(URI.create(host + "/dadosabertos/senador/5672.json")), canned.uris);
    }
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned(MATTER_BODY).install()) {
      assertTrue(Senado.getMatter(160000).isPresent());
      assertEquals(List.of(URI.create(host + "/dadosabertos/materia/160000.json")), canned.uris);
    }
  }

  @Test
  void nonObjectReplyAndNonStringOptionalFieldAreUpstream() {
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned("[]").install()) {
      BrasilInterfaceApiException error =
          assertThrows(BrasilInterfaceApiException.class, Senado::listSenators);
      assertEquals(ApiErrorKind.UPSTREAM, error.getKind());
      assertEquals(1, canned.uris.size());
    }
    String badEmail = SENATOR_BODY.replace("\"sen.alanrick@senado.leg.br\"", "123");
    try (DefaultHostTest.Canned canned = new DefaultHostTest.Canned(badEmail).install()) {
      BrasilInterfaceApiException error =
          assertThrows(BrasilInterfaceApiException.class, () -> Senado.getSenator(5672));
      assertEquals(ApiErrorKind.UPSTREAM, error.getKind());
      assertEquals(1, canned.uris.size());
    }
  }
}
