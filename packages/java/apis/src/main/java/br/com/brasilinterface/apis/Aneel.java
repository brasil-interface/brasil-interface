package br.com.brasilinterface.apis;

import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** ANEEL Dados Abertos CKAN v3 client (spec domain {@code aneel}). */
public final class Aneel {
  private static final String FLAGS_FN = "aneel.listTariffFlags";
  private static final String DATASETS_FN = "aneel.searchDatasets";
  private static final String BASE = "https://dadosabertos.aneel.gov.br";
  private static final String RESOURCE_ID = "0591b8f6-fe54-437b-b72b-1aa2efd46e42";
  private static final int FLAG_PAGE_SIZE = 50;
  private static final int DATASET_PAGE_SIZE = 20;
  private static final long MAX_PAGE = 1_000_000L;
  private static final Pattern UNRESERVED = Pattern.compile("[A-Za-z0-9._~-]");

  private Aneel() {}

  /** One activated electricity tariff flag record (aneel.R3). */
  public record TariffFlag(
      long id,
      String generatedDate,
      String competenceDate,
      String flagName,
      String additionalValue) {}

  /** One page of tariff flags (aneel.R3). */
  public record TariffFlagPage(List<TariffFlag> items, boolean hasMore) {}

  /** Search query record for {@link #searchDatasets(AneelDatasetSearchQuery)} (aneel.R4). */
  public record AneelDatasetSearchQuery(@Nullable String query, Optional<Long> page) {}

  /** One public ANEEL dataset summary (aneel.R6). */
  public record AneelDatasetSummary(
      String id,
      String name,
      String title,
      Optional<String> notes,
      Optional<String> organization,
      long resourceCount,
      Optional<String> modifiedAt,
      Optional<String> licenseTitle) {}

  /** One page of dataset summaries (aneel.R6). */
  public record AneelDatasetPage(List<AneelDatasetSummary> items, boolean hasMore) {}

  /** Lists one page of ANEEL activated electricity tariff flags (50 per page). */
  public static TariffFlagPage listTariffFlags(long page) {
    return listTariffFlags(page, ClientOptions.builder().build());
  }

  /** As {@link #listTariffFlags(long)}, with client options. */
  public static TariffFlagPage listTariffFlags(long page, ClientOptions options) {
    Http.Client client = Http.clientOf(FLAGS_FN, BASE, options);
    checkPage(FLAGS_FN, page);
    long offset = (page - 1) * FLAG_PAGE_SIZE;
    String path =
        "/api/3/action/datastore_search?resource_id="
            + RESOURCE_ID
            + "&limit="
            + FLAG_PAGE_SIZE
            + "&offset="
            + offset;
    Object body = Http.getJsonKeepingNumbers(client, path, "aneel.R7");
    Item result = envelopeOf(FLAGS_FN, body);
    long total = wholeOf(FLAGS_FN, result, "total");
    List<TariffFlag> items = result.items("records").stream().map(Aneel::flagOf).toList();
    return new TariffFlagPage(items, offset + items.size() < total);
  }

  /** Searches public ANEEL datasets by text (20 results per page). */
  public static AneelDatasetPage searchDatasets(@Nullable AneelDatasetSearchQuery query) {
    return searchDatasets(query, ClientOptions.builder().build());
  }

  /** As {@link #searchDatasets(AneelDatasetSearchQuery)}, with client options. */
  public static AneelDatasetPage searchDatasets(
      @Nullable AneelDatasetSearchQuery query, ClientOptions options) {
    Http.Client client = Http.clientOf(DATASETS_FN, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(
          DATASETS_FN, "query", "aneel.R4", DATASETS_FN + ": query must be an object");
    }
    String text = queryTextOf(query.query());
    long page = query.page().orElse(1L);
    checkPage(DATASETS_FN, page);
    long start = (page - 1) * DATASET_PAGE_SIZE;
    String path =
        "/api/3/action/package_search?q="
            + encodeValue(text)
            + "&rows="
            + DATASET_PAGE_SIZE
            + "&start="
            + start;
    Object body = Http.getJsonKeepingNumbers(client, path, "aneel.R7");
    Item result = envelopeOf(DATASETS_FN, body);
    long count = wholeOf(DATASETS_FN, result, "count");
    List<AneelDatasetSummary> items =
        result.items("results").stream().map(Aneel::datasetOf).toList();
    return new AneelDatasetPage(items, start + items.size() < count);
  }

  private static void checkPage(String fn, long page) {
    if (page < 1 || page > MAX_PAGE) {
      throw Http.invalidArgument(
          fn, "page", "aneel.R1", fn + ": page must be an integer from 1 to 1000000");
    }
  }

  private static String queryTextOf(@Nullable String value) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(
          DATASETS_FN, "query", "aneel.R4", DATASETS_FN + ": query is over 256 code points");
    }
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidInput(
          DATASETS_FN, "query", "aneel.R4", DATASETS_FN + ": query is not valid text");
    }
    String text = Text.trimmed(value);
    if (text.isEmpty()) {
      throw Http.invalidArgument(
          DATASETS_FN, "query", "aneel.R4", DATASETS_FN + ": query is empty");
    }
    return text;
  }

  private static String encodeValue(String text) {
    StringBuilder out = new StringBuilder();
    for (byte b : text.getBytes(StandardCharsets.UTF_8)) {
      int v = b & 0xff;
      if (v < 0x80 && UNRESERVED.matcher(String.valueOf((char) v)).matches()) {
        out.append((char) v);
      } else {
        out.append('%').append(HexFormat.of().withUpperCase().toHexDigits(b));
      }
    }
    return out.toString();
  }

  private static Item envelopeOf(String fn, Object body) {
    if (!(body instanceof Map<?, ?> map)) {
      throw Http.mismatch(fn);
    }
    if (!Boolean.TRUE.equals(map.get("success"))) {
      throw Http.mismatch(fn);
    }
    Object result = map.get("result");
    if (!(result instanceof Map<?, ?>)) {
      throw Http.mismatch(fn);
    }
    return new Item(fn, result);
  }

  private static long wholeOf(String fn, Item item, String key) {
    return item.optWhole(key).orElseThrow(() -> Http.mismatch(fn));
  }

  private static String isoDate(String fn, Item item, String key) {
    String text = item.text(key);
    if (BcbSgs.dayOf(text).isEmpty()) {
      throw Http.mismatch(fn);
    }
    return text;
  }

  private static TariffFlag flagOf(Item row) {
    return new TariffFlag(
        wholeOf(FLAGS_FN, row, "_id"),
        isoDate(FLAGS_FN, row, "DatGeracaoConjuntoDados"),
        isoDate(FLAGS_FN, row, "DatCompetencia"),
        row.text("NomBandeiraAcionada"),
        row.text("VlrAdicionalBandeira"));
  }

  private static Optional<String> orgTitle(Item row) {
    return row.optItem("organization").flatMap(org -> org.optText("title"));
  }

  private static AneelDatasetSummary datasetOf(Item row) {
    return new AneelDatasetSummary(
        row.text("id"),
        row.text("name"),
        row.text("title"),
        row.optText("notes"),
        orgTitle(row),
        wholeOf(DATASETS_FN, row, "num_resources"),
        row.optText("metadata_modified"),
        row.optText("license_title"));
  }
}
