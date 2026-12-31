package br.com.brasilinterface.apis;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Banco Central Olinda {@code taxaJuros} v2 interest rates (domain {@code bcbRates}). */
public final class BcbRates {
  private static final String FN_HOME = "bcbRates.listHomeLoanRates";
  private static final String FN_DAILY = "bcbRates.listDailyRates";
  private static final String FN_PERIODS = "bcbRates.listDailyPeriods";
  private static final String BASE = "https://olinda.bcb.gov.br";
  private static final String HOME_PATH =
      "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes";
  private static final String DAILY_PATH =
      "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo";
  private static final String PERIODS_PATH =
      "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas";
  private static final int PAGE_SIZE = 100;
  private static final long MAX_PAGE = 10_000_000L;
  private static final Pattern YEAR_MONTH = Pattern.compile("[0-9]{4}-(0[1-9]|1[0-2])");
  private static final Pattern UNRESERVED = Pattern.compile("[A-Za-z0-9._~-]");

  private BcbRates() {}

  /** Query parameters for {@link #listHomeLoanRates(HomeLoanRatesQuery, ClientOptions)}. */
  public record HomeLoanRatesQuery(
      @Nullable String yearMonth, @Nullable String modality, @Nullable Long page) {}

  /** One monthly home-loan average rate row ({@code tipoModalidade = 'M'}, not a credit offer). */
  public record HomeLoanRate(
      String yearMonth,
      String monthLabel,
      String modality,
      long position,
      String institution,
      String cnpj8,
      String ratePerMonth,
      String ratePerYear) {}

  /** One page of up to 100 monthly home-loan interest rates (bcbRates.R5). */
  public record HomeLoanRatePage(List<HomeLoanRate> items, boolean hasMore) {}

  /** Query parameters for {@link #listDailyRates(DailyRatesQuery, ClientOptions)}. */
  public record DailyRatesQuery(
      @Nullable String startDate,
      @Nullable String segment,
      @Nullable String modality,
      @Nullable Long page) {}

  /** One daily average interest rate row ({@code tipoModalidade = 'D'}, not a credit offer). */
  public record DailyRate(
      String startDate,
      String endDate,
      String segment,
      String modality,
      long position,
      String institution,
      String cnpj8,
      String ratePerMonth,
      String ratePerYear) {}

  /** One page of up to 100 daily interest rates (bcbRates.R10). */
  public record DailyRatePage(List<DailyRate> items, boolean hasMore) {}

  /** One available daily period from {@code ConsultaDatas} (newest first, bcbRates.R11). */
  public record DailyPeriod(String startDate, String endDate) {}

  /** Lists one page of monthly home-loan average rates with default options. */
  public static HomeLoanRatePage listHomeLoanRates(@Nullable HomeLoanRatesQuery query) {
    return listHomeLoanRates(query, ClientOptions.builder().build());
  }

  /** Lists one page of up to 100 monthly home-loan average rates ({@code $top=101}). */
  public static HomeLoanRatePage listHomeLoanRates(
      @Nullable HomeLoanRatesQuery query, ClientOptions options) {
    final Http.Client client = Http.clientOf(FN_HOME, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(FN_HOME, "query", "bcbRates.R1", FN_HOME + ": query is null");
    }
    String yearMonth = checkText(FN_HOME, "yearMonth", "bcbRates.R1", query.yearMonth());
    if (!YEAR_MONTH.matcher(yearMonth).matches()) {
      throw Http.invalidArgument(
          FN_HOME, "yearMonth", "bcbRates.R1", FN_HOME + ": yearMonth must match YYYY-MM");
    }
    String modality =
        query.modality() == null
            ? null
            : checkText(FN_HOME, "modality", "bcbRates.R2", query.modality());
    long page = checkPage(FN_HOME, query.page());
    String filter = "anoMes%20eq%20%27" + literalOf(yearMonth) + "%27";
    if (modality != null) {
      filter += "%20and%20Modalidade%20eq%20%27" + literalOf(modality) + "%27";
    }
    long skip = (page - 1L) * PAGE_SIZE;
    String path =
        HOME_PATH
            + "?$filter="
            + filter
            + "&$top="
            + (PAGE_SIZE + 1)
            + "&$skip="
            + skip
            + "&$format=json";
    Object body = Http.getJsonKeepingNumbers(client, path, "bcbRates.R6");
    List<HomeLoanRate> rows =
        new Item(FN_HOME, body).items("value").stream().map(BcbRates::homeLoanRateOf).toList();
    boolean hasMore = rows.size() > PAGE_SIZE;
    List<HomeLoanRate> items = hasMore ? new ArrayList<>(rows.subList(0, PAGE_SIZE)) : rows;
    return new HomeLoanRatePage(List.copyOf(items), hasMore);
  }

  /** Lists one page of daily average interest rates with default options. */
  public static DailyRatePage listDailyRates(@Nullable DailyRatesQuery query) {
    return listDailyRates(query, ClientOptions.builder().build());
  }

  /** Lists one page of up to 100 daily average interest rates ({@code $top=101}). */
  public static DailyRatePage listDailyRates(
      @Nullable DailyRatesQuery query, ClientOptions options) {
    final Http.Client client = Http.clientOf(FN_DAILY, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(FN_DAILY, "query", "bcbRates.R1", FN_DAILY + ": query is null");
    }
    String startDate = checkText(FN_DAILY, "startDate", "bcbRates.R9", query.startDate());
    if (BcbSgs.dayOf(startDate).isEmpty()) {
      throw Http.invalidArgument(
          FN_DAILY, "startDate", "bcbRates.R9", FN_DAILY + ": startDate must be a real YYYY-MM-DD");
    }
    String segment =
        query.segment() == null
            ? null
            : checkText(FN_DAILY, "segment", "bcbRates.R9", query.segment());
    String modality =
        query.modality() == null
            ? null
            : checkText(FN_DAILY, "modality", "bcbRates.R2", query.modality());
    long page = checkPage(FN_DAILY, query.page());
    String filter = "InicioPeriodo%20eq%20%27" + literalOf(startDate) + "%27";
    if (segment != null) {
      filter += "%20and%20Segmento%20eq%20%27" + literalOf(segment) + "%27";
    }
    if (modality != null) {
      filter += "%20and%20Modalidade%20eq%20%27" + literalOf(modality) + "%27";
    }
    long skip = (page - 1L) * PAGE_SIZE;
    String path =
        DAILY_PATH
            + "?$filter="
            + filter
            + "&$top="
            + (PAGE_SIZE + 1)
            + "&$skip="
            + skip
            + "&$format=json";
    Object body = Http.getJsonKeepingNumbers(client, path, "bcbRates.R6");
    List<DailyRate> rows =
        new Item(FN_DAILY, body).items("value").stream().map(BcbRates::dailyRateOf).toList();
    boolean hasMore = rows.size() > PAGE_SIZE;
    List<DailyRate> items = hasMore ? new ArrayList<>(rows.subList(0, PAGE_SIZE)) : rows;
    return new DailyRatePage(List.copyOf(items), hasMore);
  }

  /** Lists available daily periods from {@code ConsultaDatas} with default options. */
  public static List<DailyPeriod> listDailyPeriods() {
    return listDailyPeriods(ClientOptions.builder().build());
  }

  /** Lists available daily periods from {@code ConsultaDatas} (newest first). */
  public static List<DailyPeriod> listDailyPeriods(ClientOptions options) {
    final Http.Client client = Http.clientOf(FN_PERIODS, BASE, options);
    Object body =
        Http.getJsonKeepingNumbers(
            client,
            PERIODS_PATH
                + "?$filter=tipoModalidade%20eq%20%27D%27"
                + "&$orderby=inicioPeriodo%20desc&$format=json",
            "bcbRates.R6");
    return new Item(FN_PERIODS, body)
        .items("value").stream()
            .map(row -> new DailyPeriod(row.text("inicioPeriodo"), row.text("fimPeriodo")))
            .toList();
  }

  private static long checkPage(String fn, @Nullable Long raw) {
    long page = raw == null ? 1L : raw;
    if (page < 1L || page > MAX_PAGE) {
      throw Http.invalidArgument(
          fn, "page", "bcbRates.R3", fn + ": page must be between 1 and " + MAX_PAGE);
    }
    return page;
  }

  private static String checkText(String fn, String field, String rule, @Nullable String value) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(fn, field, rule, fn + ": " + field + " is over 256 code points");
    }
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidInput(fn, field, rule, fn + ": " + field + " is not valid text");
    }
    String text = Text.trimmed(value);
    if (text.isEmpty()) {
      throw Http.invalidArgument(fn, field, rule, fn + ": " + field + " is empty");
    }
    return text;
  }

  private static String literalOf(String text) {
    StringBuilder out = new StringBuilder();
    for (byte b : text.replace("'", "''").getBytes(StandardCharsets.UTF_8)) {
      int v = b & 0xff;
      if (v < 0x80 && UNRESERVED.matcher(String.valueOf((char) v)).matches()) {
        out.append((char) v);
      } else {
        out.append('%').append(HexFormat.of().withUpperCase().toHexDigits(b));
      }
    }
    return out.toString();
  }

  private static HomeLoanRate homeLoanRateOf(Item row) {
    return new HomeLoanRate(
        row.text("anoMes"),
        row.text("Mes"),
        row.text("Modalidade"),
        row.optWhole("Posicao").orElseThrow(() -> Http.mismatch(FN_HOME)),
        row.text("InstituicaoFinanceira"),
        row.text("cnpj8"),
        row.decimal("TaxaJurosAoMes"),
        row.decimal("TaxaJurosAoAno"));
  }

  private static DailyRate dailyRateOf(Item row) {
    return new DailyRate(
        row.text("InicioPeriodo"),
        row.text("FimPeriodo"),
        row.text("Segmento"),
        row.text("Modalidade"),
        row.optWhole("Posicao").orElseThrow(() -> Http.mismatch(FN_DAILY)),
        row.text("InstituicaoFinanceira"),
        row.text("cnpj8"),
        row.decimal("TaxaJurosAoMes"),
        row.decimal("TaxaJurosAoAno"));
  }
}
