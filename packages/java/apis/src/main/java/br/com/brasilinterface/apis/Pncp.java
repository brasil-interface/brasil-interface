package br.com.brasilinterface.apis;

import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * PNCP (Portal Nacional de Contratações Públicas) public API client ({@code pncp.R1} to {@code
 * R9}). Endpoint discovery referenced {@code github.com/Mcp-Brasil/mcp-brasil} (MIT); no code was
 * copied.
 */
public final class Pncp {
  private static final String LIST_FN = "pncp.listTenders";
  private static final String ORGAN_FN = "pncp.getOrgan";
  private static final String BASE = "https://pncp.gov.br";
  private static final int PAGE_SIZE = 10;
  private static final long MODALITY_MAX = 9999L;
  private static final long WHOLE_MAX = 9_007_199_254_740_991L;
  private static final Pattern ISO_DAY = Pattern.compile("[0-9]{4}-[0-9]{2}-[0-9]{2}");
  private static final Pattern WHOLE = Pattern.compile("[0-9]+");
  private static final Pattern CNPJ_SEPS = Pattern.compile("[./\\- ]");
  private static final Pattern CNPJ_DIGITS = Pattern.compile("[0-9A-Za-z]{12}[0-9]{2}");
  private static final DateTimeFormatter COMPACT =
      DateTimeFormatter.ofPattern("uuuuMMdd", Locale.ROOT);

  private Pncp() {}

  /** Query parameters for {@link #listTenders(TenderQuery)}. */
  public record TenderQuery(
      @Nullable String startDate, @Nullable String endDate, long modality, Optional<Long> page) {}

  /** Public procurement notice summary returned by {@link #listTenders(TenderQuery)}. */
  public record Tender(
      String controlNumber,
      String purchaseNumber,
      long year,
      Optional<String> process,
      String organCnpj,
      String organName,
      String unitName,
      String municipality,
      String uf,
      long modalityId,
      String modalityName,
      String status,
      String description,
      Optional<String> estimatedTotal,
      String publishedAt) {}

  /** One page of {@link Tender} notices. */
  public record TenderPage(List<Tender> items, boolean hasMore) {}

  /** Public government organ metadata returned by {@link #getOrgan(String)}. */
  public record Organ(
      String cnpj,
      String legalName,
      Optional<String> tradeName,
      Optional<String> legalNatureCode,
      Optional<String> legalNature,
      Optional<String> sphere,
      Optional<String> power,
      Optional<String> status,
      boolean active,
      boolean validated) {}

  /** Lists one page of public procurement notices published on PNCP. */
  public static TenderPage listTenders(@Nullable TenderQuery query) {
    return listTenders(query, ClientOptions.builder().build());
  }

  /** As {@link #listTenders(TenderQuery)}, with client options. */
  public static TenderPage listTenders(@Nullable TenderQuery query, ClientOptions options) {
    final Http.Client client = Http.clientOf(LIST_FN, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(LIST_FN, "query", "pncp.R2", "query must be an object");
    }
    LocalDate start = parseDate("startDate", query.startDate());
    LocalDate end = parseDate("endDate", query.endDate());
    if (query.modality() < 1 || query.modality() > MODALITY_MAX) {
      throw Http.invalidArgument(LIST_FN, "modality", "pncp.R2", "modality must be in [1, 9999]");
    }
    long page = query.page().orElse(1L);
    if (page < 1 || page > WHOLE_MAX) {
      throw Http.invalidArgument(LIST_FN, "page", "pncp.R2", "page must be in [1, 2^53 - 1]");
    }
    if (start.isAfter(end)) {
      throw Http.invalidArgument(
          LIST_FN, "endDate", "pncp.R2", "endDate must be on or after startDate");
    }
    String path =
        "/api/consulta/v1/contratacoes/publicacao?dataInicial="
            + COMPACT.format(start)
            + "&dataFinal="
            + COMPACT.format(end)
            + "&codigoModalidadeContratacao="
            + query.modality()
            + "&pagina="
            + page
            + "&tamanhoPagina="
            + PAGE_SIZE;
    Http.Reply reply = Http.get(client, path);
    if (reply.status() == 404) {
      throw Http.notFound(LIST_FN, "pncp.R7");
    }
    if (reply.status() == 204) {
      return new TenderPage(List.of(), false);
    }
    Object parsed = Json.parseKeepingNumbers(reply.text());
    if (!(parsed instanceof Map<?, ?> body) || !(body.get("data") instanceof List<?> rows)) {
      throw Http.mismatch(LIST_FN);
    }
    boolean hasMore = hasMoreOf(body);
    List<Tender> items = new ArrayList<>(rows.size());
    for (Object raw : rows) {
      items.add(tenderOf(raw));
    }
    return new TenderPage(items, hasMore);
  }

  /** Looks up public metadata for a government organ by CNPJ, or empty on HTTP 404. */
  public static Optional<Organ> getOrgan(@Nullable String cnpj) {
    return getOrgan(cnpj, ClientOptions.builder().build());
  }

  /** As {@link #getOrgan(String)}, with client options. */
  public static Optional<Organ> getOrgan(@Nullable String cnpj, ClientOptions options) {
    Http.Client client = Http.clientOf(ORGAN_FN, BASE, options);
    String digits = cnpjOf(cnpj);
    Http.Reply reply =
        Http.get(client, "/api/pncp/v1/orgaos/" + digits, new Http.Refusal("cnpj", "pncp.R5"));
    if (reply.status() == 404) {
      return Optional.empty();
    }
    Object parsed = Json.parseOrNone(reply.text());
    if (!(parsed instanceof Map<?, ?> body)) {
      throw Http.mismatch(ORGAN_FN);
    }
    Item item = new Item(ORGAN_FN, body);
    return Optional.of(
        new Organ(
            item.text("cnpj"),
            item.text("razaoSocial"),
            optStr(body, item, "nomeFantasia"),
            optStr(body, item, "codigoNaturezaJuridica"),
            optStr(body, item, "descricaoNaturezaJuridica"),
            optStr(body, item, "esferaId"),
            optStr(body, item, "poderId"),
            optStr(body, item, "situacaoCadastral"),
            boolOf(ORGAN_FN, body, "statusAtivo"),
            boolOf(ORGAN_FN, body, "validado")));
  }

  private static LocalDate parseDate(String field, @Nullable String value) {
    if (value == null) {
      throw Http.invalidArgument(LIST_FN, field, "pncp.R2", field + " must be a string");
    }
    if (!ISO_DAY.matcher(value).matches()) {
      throw Http.invalidInput(LIST_FN, field, "pncp.R2", field + " is not an ISO date");
    }
    return BcbSgs.dayOf(value)
        .orElseThrow(
            () -> Http.invalidInput(LIST_FN, field, "pncp.R2", field + " is not an ISO date"));
  }

  private static String cnpjOf(@Nullable String value) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(ORGAN_FN, "cnpj", "pncp.R5", "cnpj is over 256 code points");
    }
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidInput(ORGAN_FN, "cnpj", "pncp.R5", "cnpj is not valid text");
    }
    String digits = CNPJ_SEPS.matcher(Text.trimmed(value)).replaceAll("");
    if (!CNPJ_DIGITS.matcher(digits).matches()) {
      throw Http.invalidArgument(
          ORGAN_FN, "cnpj", "pncp.R5", "cnpj must be 12 alphanumeric characters and 2 digits");
    }
    return digits.toUpperCase(Locale.ROOT);
  }

  private static Tender tenderOf(Object raw) {
    if (!(raw instanceof Map<?, ?> row)) {
      throw Http.mismatch(LIST_FN);
    }
    Item item = new Item(LIST_FN, row);
    Item organ = item.item("orgaoEntidade");
    Item unit = item.item("unidadeOrgao");
    Optional<String> estimated =
        isMissing(row, "valorTotalEstimado")
            ? Optional.empty()
            : Optional.of(item.decimal("valorTotalEstimado"));
    return new Tender(
        item.text("numeroControlePNCP"),
        item.text("numeroCompra"),
        wholeOf(row.get("anoCompra")),
        optStr(row, item, "processo"),
        organ.text("cnpj"),
        organ.text("razaoSocial"),
        unit.text("nomeUnidade"),
        unit.text("municipioNome"),
        unit.text("ufSigla"),
        wholeOf(row.get("modalidadeId")),
        item.text("modalidadeNome"),
        item.text("situacaoCompraNome"),
        item.text("objetoCompra"),
        estimated,
        item.text("dataPublicacaoPncp"));
  }

  private static boolean hasMoreOf(Map<?, ?> body) {
    if (!isMissing(body, "paginasRestantes")) {
      return wholeOf(body.get("paginasRestantes")) > 0;
    }
    if (!isMissing(body, "numeroPagina") && !isMissing(body, "totalPaginas")) {
      return wholeOf(body.get("numeroPagina")) < wholeOf(body.get("totalPaginas"));
    }
    throw Http.mismatch(LIST_FN);
  }

  private static long wholeOf(@Nullable Object value) {
    if (!(value instanceof Json.NumberText num)) {
      throw Http.mismatch(LIST_FN);
    }
    String text = num.text();
    if (!WHOLE.matcher(text).matches() || text.length() > 16) {
      throw Http.mismatch(LIST_FN);
    }
    long parsed = Long.parseLong(text);
    if (parsed > WHOLE_MAX) {
      throw Http.mismatch(LIST_FN);
    }
    return parsed;
  }

  private static boolean isMissing(Map<?, ?> row, String key) {
    Object value = row.get(key);
    return value == null || value == Json.NONE;
  }

  private static Optional<String> optStr(Map<?, ?> row, Item item, String key) {
    return isMissing(row, key) ? Optional.empty() : Optional.of(item.text(key));
  }

  private static boolean boolOf(String fn, Map<?, ?> row, String key) {
    Object value = row.get(key);
    if (!(value instanceof Boolean flag)) {
      throw Http.mismatch(fn);
    }
    return flag;
  }
}
