package br.com.brasilinterface.apis;

import static br.com.brasilinterface.apis.DefaultHostTest.assertDefaultHost;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.parallel.Isolated;

/** Isolated: the default host test replaces the shared client. */
@Isolated
class TceSpTest {
  @Test
  void theTceSpRoutesUseTheTceSpHost() {
    String host = "https://transparencia.tce.sp.gov.br";
    assertDefaultHost(
        "[{\"municipio\":\"alfa\",\"municipio_extenso\":\"Alfa\"}]",
        host + "/api/json/municipios",
        TceSp::listMunicipalities);
    assertDefaultHost(
        "[{\"orgao\":\"Prefeitura\",\"mes\":\"Janeiro\",\"ds_fonte_recurso\":\"Tesouro\","
            + "\"ds_cd_aplicacao_fixo\":\"Geral\",\"ds_alinea\":\"IPTU\","
            + "\"ds_subalinea\":\"\",\"vl_arrecadacao\":\"3.792,38\"}]",
        host + "/api/json/receitas/alfa/2024/1",
        () -> TceSp.listRevenues(new TceSp.RevenueQuery("alfa", 2024, 1)));
  }

  @Test
  void rejectsInvalidQueriesBeforeRequest() {
    var nullErr = assertThrows(BrasilInterfaceApiException.class, () -> TceSp.listRevenues(null));
    assertEquals(Optional.of("query"), nullErr.getField());

    var nullMunicipality =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> TceSp.listRevenues(new TceSp.RevenueQuery(null, 2024, 1)));
    assertEquals(Optional.of("municipality"), nullMunicipality.getField());

    var longSlug =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> TceSp.listRevenues(new TceSp.RevenueQuery("a".repeat(257), 2024, 1)));
    assertEquals(Optional.of("municipality"), longSlug.getField());

    var badSlug =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> TceSp.listRevenues(new TceSp.RevenueQuery("../admin", 2024, 1)));
    assertEquals(Optional.of("municipality"), badSlug.getField());

    var badYear =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> TceSp.listRevenues(new TceSp.RevenueQuery("alfa", 2101, 1)));
    assertEquals(Optional.of("year"), badYear.getField());

    var badMonth =
        assertThrows(
            BrasilInterfaceApiException.class,
            () -> TceSp.listRevenues(new TceSp.RevenueQuery("alfa", 2024, 13)));
    assertEquals(Optional.of("month"), badMonth.getField());
  }

  @Test
  void checksOptionsBeforeQuery() {
    var err =
        assertThrows(
            BrasilInterfaceApiException.class,
            () ->
                TceSp.listRevenues(
                    new TceSp.RevenueQuery("bad!", 1, 99),
                    ClientOptions.builder().timeout(java.time.Duration.ZERO).build()));
    assertEquals(Optional.of("timeout"), err.getField());
  }
}
