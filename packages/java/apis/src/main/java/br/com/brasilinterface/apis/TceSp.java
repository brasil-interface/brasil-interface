package br.com.brasilinterface.apis;

import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/**
 * TCE-SP Transparência API: municipalities and monthly revenues (spec domain {@code tceSp}).
 *
 * <p>Municipal expenses are intentionally excluded (PESSOA FÍSICA PII and size; DEC-680). Monetary
 * {@code amount} ({@code vl_arrecadacao}) stays verbatim in Brazilian format (e.g. {@code
 * "3.792,38"}), without numeric conversion (DEC-681).
 */
public final class TceSp {
  private static final String BASE = "https://transparencia.tce.sp.gov.br";
  private static final String RULE_QUERY = "tceSp.R2";
  private static final int MAX_CODE_POINTS = 256;
  private static final Pattern SLUG = Pattern.compile("[A-Za-z0-9]+(-[A-Za-z0-9]+)*");
  private static final long YEAR_MIN = 2014;
  private static final long YEAR_MAX = 2100;
  private static final long MONTH_MIN = 1;
  private static final long MONTH_MAX = 12;

  private TceSp() {}

  /** A São Paulo municipality audited by TCE-SP. */
  public record TceSpMunicipality(String slug, String name) {}

  /** Input record for {@link #listRevenues(RevenueQuery, ClientOptions)} (tceSp.R2, DEC-682). */
  public record RevenueQuery(@Nullable String municipality, long year, long month) {}

  /**
   * One monthly municipal revenue row from TCE-SP.
   *
   * <p>{@code amount} stays verbatim in Brazilian format (e.g. {@code "3.792,38"}), without numeric
   * conversion (DEC-681).
   */
  public record Revenue(
      String agency,
      String month,
      String source,
      String application,
      String heading,
      String subheading,
      String amount) {}

  /** Lists São Paulo municipalities audited by TCE-SP, sorted ascending by {@code slug}. */
  public static List<TceSpMunicipality> listMunicipalities() {
    return listMunicipalities(ClientOptions.builder().build());
  }

  /** As {@link #listMunicipalities()}, with client options. */
  public static List<TceSpMunicipality> listMunicipalities(ClientOptions options) {
    String fn = "tceSp.listMunicipalities";
    Object body = Http.getJson(Http.clientOf(fn, BASE, options), "/api/json/municipios");
    return Item.listOf(fn, body, TceSp::municipalityOf).stream()
        .sorted(Comparator.comparing(TceSpMunicipality::slug))
        .toList();
  }

  /** Lists monthly revenues for a TCE-SP municipality in server order. */
  public static List<Revenue> listRevenues(@Nullable RevenueQuery query) {
    return listRevenues(query, ClientOptions.builder().build());
  }

  /** As {@link #listRevenues(RevenueQuery)}, with client options. */
  public static List<Revenue> listRevenues(@Nullable RevenueQuery query, ClientOptions options) {
    String fn = "tceSp.listRevenues";
    Http.Client client = Http.clientOf(fn, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(fn, "query", RULE_QUERY, fn + ": query must not be null");
    }
    String slug = validateMunicipality(fn, query.municipality());
    long year = validateRange(fn, query.year(), "year", YEAR_MIN, YEAR_MAX);
    long month = validateRange(fn, query.month(), "month", MONTH_MIN, MONTH_MAX);
    Object body = Http.getJson(client, "/api/json/receitas/" + slug + "/" + year + "/" + month);
    return Item.listOf(fn, body, TceSp::revenueOf);
  }

  private static String validateMunicipality(String fn, @Nullable String raw) {
    if (raw == null) {
      throw Http.invalidArgument(
          fn, "municipality", RULE_QUERY, fn + ": municipality must be a string");
    }
    if (raw.codePointCount(0, raw.length()) > MAX_CODE_POINTS) {
      throw Http.invalidArgument(
          fn, "municipality", RULE_QUERY, fn + ": municipality exceeds 256 code points");
    }
    String slug = Text.trimmed(raw);
    if (!SLUG.matcher(slug).matches()) {
      throw Http.invalidArgument(
          fn,
          "municipality",
          RULE_QUERY,
          fn + ": municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$");
    }
    return slug.toLowerCase(Locale.ROOT);
  }

  private static long validateRange(String fn, long value, String field, long lo, long hi) {
    if (value < lo || value > hi) {
      throw Http.invalidArgument(
          fn, field, RULE_QUERY, fn + ": " + field + " must be between " + lo + " and " + hi);
    }
    return value;
  }

  private static TceSpMunicipality municipalityOf(Item raw) {
    return new TceSpMunicipality(raw.text("municipio"), raw.text("municipio_extenso"));
  }

  private static Revenue revenueOf(Item raw) {
    return new Revenue(
        raw.text("orgao"),
        raw.text("mes"),
        raw.text("ds_fonte_recurso"),
        raw.text("ds_cd_aplicacao_fixo"),
        raw.text("ds_alinea"),
        raw.text("ds_subalinea"),
        raw.text("vl_arrecadacao"));
  }
}
