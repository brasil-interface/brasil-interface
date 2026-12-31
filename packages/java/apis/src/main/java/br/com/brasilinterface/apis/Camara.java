package br.com.brasilinterface.apis;

import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Câmara dos Deputados Dados Abertos API v2 client (spec domain {@code camara}). */
public final class Camara {
  private static final String BASE = "https://dadosabertos.camara.leg.br";
  private static final long MAX_ID = 9_007_199_254_740_991L;
  private static final long MIN_YEAR = 1900L;
  private static final long MAX_YEAR = 2199L;
  private static final Pattern BILL_TYPE = Pattern.compile("[A-Za-z]{1,10}");

  private Camara() {}

  /** One federal deputy row from {@code GET /api/v2/deputados} (camara.R5). */
  public record DeputySummary(
      long id,
      String name,
      String party,
      String uf,
      long legislature,
      Optional<String> photo,
      Optional<String> email) {}

  /** Public details of one deputy from {@code GET /api/v2/deputados/{deputyId}} (camara.R6). */
  public record Deputy(
      long id,
      String name,
      String civilName,
      String party,
      String uf,
      long legislature,
      Optional<String> status,
      Optional<String> email,
      Optional<String> photo,
      Optional<String> education,
      Optional<String> birthUf,
      Optional<String> birthCity,
      Optional<String> website) {}

  /** One legislative bill row from {@code GET /api/v2/proposicoes} (camara.R7). */
  public record BillSummary(
      long id,
      String billType,
      long typeCode,
      long number,
      long year,
      String summary,
      Optional<String> presentedAt) {}

  /** One page of legislative bills from {@code GET /api/v2/proposicoes} (camara.R7). */
  public record BillPage(List<BillSummary> items, boolean hasMore) {}

  /** Public details of one legislative bill from {@code GET /api/v2/proposicoes/{billId}} (R7). */
  public record Bill(
      long id,
      String billType,
      long typeCode,
      long number,
      long year,
      String summary,
      Optional<String> presentedAt,
      Optional<String> typeDescription,
      Optional<String> detailedSummary,
      Optional<String> keywords,
      Optional<String> status,
      Optional<String> statusBody,
      Optional<String> fullText) {}

  /** List federal deputies of one UF (up to 100 per call). */
  public static List<DeputySummary> listDeputies(@Nullable String uf) {
    return listDeputies(uf, ClientOptions.builder().build());
  }

  /** As {@link #listDeputies(String)}, with client options. */
  public static List<DeputySummary> listDeputies(@Nullable String uf, ClientOptions options) {
    String fn = "camara.listDeputies";
    Http.Client client = Http.clientOf(fn, BASE, options);
    String code = Text.ufOf(fn, uf);
    String path = "/api/v2/deputados?siglaUf=" + code + "&itens=100&ordem=ASC&ordenarPor=nome";
    Http.Reply reply = Http.get(client, path);
    if (reply.status() == 404) {
      throw Http.notFound(fn, "camara.R8");
    }
    return new Item(fn, Json.parseKeepingNumbers(reply.text()))
        .items("dados").stream().map(Camara::deputySummaryOf).toList();
  }

  /** Public details of one deputy by id, or empty on HTTP 404. */
  public static Optional<Deputy> getDeputy(long deputyId) {
    return getDeputy(deputyId, ClientOptions.builder().build());
  }

  /** As {@link #getDeputy(long)}, with client options. */
  public static Optional<Deputy> getDeputy(long deputyId, ClientOptions options) {
    String fn = "camara.getDeputy";
    Http.Client client = Http.clientOf(fn, BASE, options);
    long id = checkIntArg(fn, "deputyId", deputyId, 1L, MAX_ID, "camara.R2");
    Http.Reply reply = Http.get(client, "/api/v2/deputados/" + id);
    if (reply.status() == 404) {
      return Optional.empty();
    }
    return Optional.of(
        deputyOf(new Item(fn, Json.parseKeepingNumbers(reply.text())).item("dados")));
  }

  /** List one page of legislative bills by type code, year and page (up to 100 per call). */
  public static BillPage listBills(@Nullable String billType, long year, long page) {
    return listBills(billType, year, page, ClientOptions.builder().build());
  }

  /** As {@link #listBills(String, long, long)}, with client options. */
  public static BillPage listBills(
      @Nullable String billType, long year, long page, ClientOptions options) {
    String fn = "camara.listBills";
    Http.Client client = Http.clientOf(fn, BASE, options);
    String kind = billTypeOf(fn, billType);
    long validYear = checkIntArg(fn, "year", year, MIN_YEAR, MAX_YEAR, "camara.R3");
    long validPage = checkIntArg(fn, "page", page, 1L, MAX_ID, "camara.R3");
    String path =
        "/api/v2/proposicoes?siglaTipo="
            + kind
            + "&ano="
            + validYear
            + "&pagina="
            + validPage
            + "&itens=100&ordem=ASC&ordenarPor=id";
    Http.Reply reply = Http.get(client, path);
    if (reply.status() == 404) {
      throw Http.notFound(fn, "camara.R8");
    }
    Item root = new Item(fn, Json.parseKeepingNumbers(reply.text()));
    List<BillSummary> items = root.items("dados").stream().map(Camara::billSummaryOf).toList();
    boolean hasMore = false;
    for (Item link : root.items("links")) {
      if ("next".equals(link.text("rel"))) {
        hasMore = true;
      }
    }
    return new BillPage(items, hasMore);
  }

  /** Public details of one legislative bill by id, or empty on HTTP 404. */
  public static Optional<Bill> getBill(long billId) {
    return getBill(billId, ClientOptions.builder().build());
  }

  /** As {@link #getBill(long)}, with client options. */
  public static Optional<Bill> getBill(long billId, ClientOptions options) {
    String fn = "camara.getBill";
    Http.Client client = Http.clientOf(fn, BASE, options);
    long id = checkIntArg(fn, "billId", billId, 1L, MAX_ID, "camara.R2");
    Http.Reply reply = Http.get(client, "/api/v2/proposicoes/" + id);
    if (reply.status() == 404) {
      return Optional.empty();
    }
    return Optional.of(billOf(new Item(fn, Json.parseKeepingNumbers(reply.text())).item("dados")));
  }

  private static long checkIntArg(
      String fn, String field, long value, long lo, long hi, String rule) {
    if (value < lo || value > hi) {
      throw Http.invalidArgument(fn, field, rule, fn + ": " + field + " out of range");
    }
    return value;
  }

  private static String billTypeOf(String fn, @Nullable String value) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(fn, "billType", "camara.R3", fn + ": billType over 256 chars");
    }
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidInput(fn, "billType", "camara.R3", fn + ": billType is not valid text");
    }
    String raw = Text.trimmed(value);
    if (!BILL_TYPE.matcher(raw).matches()) {
      throw Http.invalidArgument(
          fn, "billType", "camara.R3", fn + ": billType must be 1 to 10 ASCII letters");
    }
    return raw.toUpperCase(java.util.Locale.ROOT);
  }

  private static long reqInt(String fn, Item row, String name, long lo) {
    long value = row.optWhole(name).orElseThrow(() -> Http.mismatch(fn));
    if (value < lo) {
      throw Http.mismatch(fn);
    }
    return value;
  }

  private static DeputySummary deputySummaryOf(Item row) {
    String fn = "camara.listDeputies";
    return new DeputySummary(
        reqInt(fn, row, "id", 1L),
        row.text("nome"),
        row.text("siglaPartido"),
        row.text("siglaUf"),
        reqInt(fn, row, "idLegislatura", 0L),
        row.optText("urlFoto"),
        row.optText("email"));
  }

  private static Deputy deputyOf(Item row) {
    String fn = "camara.getDeputy";
    Item status = row.item("ultimoStatus");
    Optional<String> email = status.optText("email");
    Optional<Item> cabinet = status.optItem("gabinete");
    if (email.isEmpty() && cabinet.isPresent()) {
      email = cabinet.get().optText("email");
    }
    return new Deputy(
        reqInt(fn, row, "id", 1L),
        status.text("nome"),
        row.text("nomeCivil"),
        status.text("siglaPartido"),
        status.text("siglaUf"),
        reqInt(fn, status, "idLegislatura", 0L),
        status.optText("situacao"),
        email,
        status.optText("urlFoto"),
        row.optText("escolaridade"),
        row.optText("ufNascimento"),
        row.optText("municipioNascimento"),
        row.optText("urlWebsite"));
  }

  private static BillSummary billSummaryOf(Item row) {
    String fn = "camara.listBills";
    return new BillSummary(
        reqInt(fn, row, "id", 1L),
        row.text("siglaTipo"),
        reqInt(fn, row, "codTipo", 0L),
        reqInt(fn, row, "numero", 0L),
        reqInt(fn, row, "ano", 0L),
        row.text("ementa"),
        row.optText("dataApresentacao"));
  }

  private static Bill billOf(Item row) {
    String fn = "camara.getBill";
    Optional<Item> proc = row.optItem("statusProposicao");
    return new Bill(
        reqInt(fn, row, "id", 1L),
        row.text("siglaTipo"),
        reqInt(fn, row, "codTipo", 0L),
        reqInt(fn, row, "numero", 0L),
        reqInt(fn, row, "ano", 0L),
        row.text("ementa"),
        row.optText("dataApresentacao"),
        row.optText("descricaoTipo"),
        row.optText("ementaDetalhada"),
        row.optText("keywords"),
        proc.flatMap(p -> p.optText("descricaoSituacao")),
        proc.flatMap(p -> p.optText("siglaOrgao")),
        row.optText("urlInteiroTeor"));
  }
}
