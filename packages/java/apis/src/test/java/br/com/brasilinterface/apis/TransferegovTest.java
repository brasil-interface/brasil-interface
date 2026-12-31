package br.com.brasilinterface.apis;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

@Isolated("one test replaces the shared client")
final class TransferegovTest {
  private static final String GOOD_ROW =
      "{\"id_plano_acao\":1,\"codigo_plano_acao\":\"c\",\"ano_plano_acao\":2024,"
          + "\"modalidade_plano_acao\":\"Especial\",\"situacao_plano_acao\":\"CIENTE\","
          + "\"cnpj_beneficiario_plano_acao\":\"11222333000181\","
          + "\"nome_beneficiario_plano_acao\":\"N\",\"uf_beneficiario_plano_acao\":\"MG\","
          + "\"nome_parlamentar_emenda_plano_acao\":\"P\","
          + "\"ano_emenda_parlamentar_plano_acao\":\"2024\","
          + "\"codigo_parlamentar_emenda_plano_acao\":\"1\","
          + "\"sequencial_emenda_parlamentar_plano_acao\":1,"
          + "\"numero_emenda_parlamentar_plano_acao\":\"1\","
          + "\"codigo_emenda_parlamentar_formatado_plano_acao\":\"1\","
          + "\"codigo_descricao_areas_politicas_publicas_plano_acao\":null,"
          + "\"descricao_programacao_orcamentaria_plano_acao\":null,"
          + "\"motivo_impedimento_plano_acao\":null,"
          + "\"valor_custeio_plano_acao\":0,\"valor_investimento_plano_acao\":0,\"id_programa\":1}";

  @Test
  void overloadsNullQueryAndLoneSurrogateThrowInvalidArgument() {
    var badYear =
        new Transferegov.ActionPlanQuery(Optional.of(2019L), Optional.empty(), Optional.empty());
    var e1 =
        assertThrows(
            BrasilInterfaceApiException.class, () -> Transferegov.listActionPlans(badYear));
    var e2 =
        assertThrows(BrasilInterfaceApiException.class, () -> Transferegov.listActionPlans(null));
    var lone =
        new Transferegov.ActionPlanQuery(
            Optional.empty(), Optional.of("12\uD80034"), Optional.empty());
    var e3 =
        assertThrows(BrasilInterfaceApiException.class, () -> Transferegov.listActionPlans(lone));
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, e1.getKind());
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, e2.getKind());
    assertEquals(ApiErrorKind.INVALID_ARGUMENT, e3.getKind());
  }

  @Test
  void nullCountFieldIsUpstream() throws Exception {
    String body = "[" + GOOD_ROW.replace("\"id_plano_acao\":1", "\"id_plano_acao\":null") + "]";
    String raw =
        "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: "
            + body.length()
            + "\r\n\r\n"
            + body;
    try (var server = new LocalServer(LocalServer.reply(raw))) {
      var opts = ClientOptions.builder().baseUrl(server.url()).build();
      var query =
          new Transferegov.ActionPlanQuery(Optional.empty(), Optional.empty(), Optional.empty());
      var err =
          assertThrows(
              BrasilInterfaceApiException.class, () -> Transferegov.listActionPlans(query, opts));
      assertEquals(ApiErrorKind.UPSTREAM, err.getKind());
    }
  }

  @Test
  void noOptionsMeansTheDefaultHost() {
    DefaultHostTest.assertDefaultHost(
        "[]",
        "https://api.transferegov.gestao.gov.br/transferenciasespeciais/plano_acao_especial"
            + "?select=id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,"
            + "situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao,"
            + "uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao,"
            + "ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao,"
            + "sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao,"
            + "codigo_emenda_parlamentar_formatado_plano_acao,"
            + "codigo_descricao_areas_politicas_publicas_plano_acao,"
            + "descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao,"
            + "valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa"
            + "&order=id_plano_acao.asc&limit=101&offset=0",
        () ->
            Transferegov.listActionPlans(
                new Transferegov.ActionPlanQuery(
                    Optional.empty(), Optional.empty(), Optional.empty())));
  }
}
