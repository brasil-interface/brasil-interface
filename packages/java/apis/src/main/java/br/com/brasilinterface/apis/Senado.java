package br.com.brasilinterface.apis;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Senado Federal Open Data API client (spec domain {@code senado}, R1 to R10). */
public final class Senado {
  private static final String BASE = "https://legis.senado.leg.br";
  private static final long MAX_CODE = 9_007_199_254_740_991L;
  private static final Pattern POS_INT = Pattern.compile("[1-9][0-9]{0,15}");

  private Senado() {}

  /** Public identification details of a senator (senado.R5, senado.R6, DEC-512). */
  public record Senator(
      String code,
      String name,
      String fullName,
      String gender,
      Optional<String> party,
      String uf,
      Optional<String> photo,
      Optional<String> page,
      Optional<String> email) {}

  /** Legislative matter returned by {@code /dadosabertos/processo} (senado.R7). */
  public record Matter(
      long id,
      long code,
      String identification,
      boolean inProgress,
      Optional<String> documentType,
      Optional<String> summary,
      Optional<String> author,
      Optional<String> presentedOn,
      Optional<String> currentStatus,
      Optional<String> document) {}

  private static @Nullable Object fetchJson(Http.Client client, String path, boolean keepNumbers) {
    Http.Reply reply = Http.get(client, path);
    if (reply.status() == 404) {
      throw Http.notFound(client.fn(), "senado.R8");
    }
    return keepNumbers ? Json.parseKeepingNumbers(reply.text()) : Json.parseOrNone(reply.text());
  }

  /** List senators currently in office with default options (senado.R2, senado.R5). */
  public static List<Senator> listSenators() {
    return listSenators(ClientOptions.builder().build());
  }

  /** As {@link #listSenators()}, with client options. */
  public static List<Senator> listSenators(ClientOptions options) {
    String fn = "senado.listSenators";
    Http.Client client = Http.clientOf(fn, BASE, options);
    Map<?, ?> body = obj(fn, fetchJson(client, "/dadosabertos/senador/lista/atual.json", false));
    Map<?, ?> root = obj(fn, body.get("ListaParlamentarEmExercicio"));
    Map<?, ?> ps = obj(fn, root.get("Parlamentares"));
    Object list = ps.get("Parlamentar");
    if (!(list instanceof List<?> items)) {
      throw Http.mismatch(fn);
    }
    return items.stream().map(item -> senatorOf(fn, item)).toList();
  }

  /** Look up a senator by numeric code with default options (senado.R1, senado.R3, senado.R6). */
  public static Optional<Senator> getSenator(long code) {
    return getSenator(code, ClientOptions.builder().build());
  }

  /** As {@link #getSenator(long)}, with client options. */
  public static Optional<Senator> getSenator(long code, ClientOptions options) {
    String fn = "senado.getSenator";
    Http.Client client = Http.clientOf(fn, BASE, options);
    checkCode(fn, code);
    Map<?, ?> body = obj(fn, fetchJson(client, "/dadosabertos/senador/" + code + ".json", false));
    Map<?, ?> det = obj(fn, body.get("DetalheParlamentar"));
    Object parl = det.get("Parlamentar");
    return isNone(parl) ? Optional.empty() : Optional.of(senatorOf(fn, parl));
  }

  /** Look up a legislative matter by numeric code with default options (senado.R1, R4, R7). */
  public static Optional<Matter> getMatter(long code) {
    return getMatter(code, ClientOptions.builder().build());
  }

  /** As {@link #getMatter(long)}, with client options. */
  public static Optional<Matter> getMatter(long code, ClientOptions options) {
    String fn = "senado.getMatter";
    Http.Client client = Http.clientOf(fn, BASE, options);
    checkCode(fn, code);
    Object body = fetchJson(client, "/dadosabertos/processo?codigoMateria=" + code, true);
    if (!(body instanceof List<?> rows)) {
      throw Http.mismatch(fn);
    }
    if (rows.isEmpty()) {
      return Optional.empty();
    }
    if (rows.size() > 1) {
      throw Http.mismatch(fn);
    }
    return Optional.of(matterOf(fn, rows.get(0)));
  }

  private static boolean isNone(@Nullable Object value) {
    return value == null || value == Json.NONE;
  }

  private static void checkCode(String fn, long code) {
    if (code < 1 || code > MAX_CODE) {
      throw Http.invalidArgument(
          fn, "code", "senado.R1", fn + ": code must be an integer from 1 to 2^53 - 1");
    }
  }

  private static Map<?, ?> obj(String fn, @Nullable Object value) {
    if (!(value instanceof Map<?, ?> map)) {
      throw Http.mismatch(fn);
    }
    return map;
  }

  private static long reqInt(String fn, Map<?, ?> map, String key) {
    Object value = map.get(key);
    if (!(value instanceof Json.NumberText num) || !POS_INT.matcher(num.text()).matches()) {
      throw Http.mismatch(fn);
    }
    long parsed = Long.parseLong(num.text());
    if (parsed > MAX_CODE) {
      throw Http.mismatch(fn);
    }
    return parsed;
  }

  private static String reqStr(String fn, Map<?, ?> map, String key) {
    Object value = map.get(key);
    if (!(value instanceof String s)) {
      throw Http.mismatch(fn);
    }
    return s;
  }

  private static Optional<String> optStr(String fn, Map<?, ?> map, String key) {
    Object value = map.get(key);
    if (isNone(value)) {
      return Optional.empty();
    }
    if (!(value instanceof String s)) {
      throw Http.mismatch(fn);
    }
    return Optional.of(s);
  }

  private static Optional<String> optDate(String fn, Map<?, ?> map, String key) {
    Optional<String> value = optStr(fn, map, key);
    if (value.isPresent() && BcbSgs.dayOf(value.get()).isEmpty()) {
      throw Http.mismatch(fn);
    }
    return value;
  }

  private static Senator senatorOf(String fn, @Nullable Object holder) {
    Map<?, ?> ip = obj(fn, obj(fn, holder).get("IdentificacaoParlamentar"));
    return new Senator(
        reqStr(fn, ip, "CodigoParlamentar"),
        reqStr(fn, ip, "NomeParlamentar"),
        reqStr(fn, ip, "NomeCompletoParlamentar"),
        reqStr(fn, ip, "SexoParlamentar"),
        optStr(fn, ip, "SiglaPartidoParlamentar"),
        reqStr(fn, ip, "UfParlamentar"),
        optStr(fn, ip, "UrlFotoParlamentar"),
        optStr(fn, ip, "UrlPaginaParlamentar"),
        optStr(fn, ip, "EmailParlamentar"));
  }

  private static Matter matterOf(String fn, @Nullable Object raw) {
    Map<?, ?> m = obj(fn, raw);
    String tram = reqStr(fn, m, "tramitando");
    boolean inProgress;
    if ("Sim".equals(tram)) {
      inProgress = true;
    } else if ("Não".equals(tram)) {
      inProgress = false;
    } else {
      throw Http.mismatch(fn);
    }
    return new Matter(
        reqInt(fn, m, "id"),
        reqInt(fn, m, "codigoMateria"),
        reqStr(fn, m, "identificacao"),
        inProgress,
        optStr(fn, m, "tipoDocumento"),
        optStr(fn, m, "ementa"),
        optStr(fn, m, "autoria"),
        optDate(fn, m, "dataApresentacao"),
        optStr(fn, m, "situacaoAtual"),
        optStr(fn, m, "urlDocumento"));
  }
}
