package br.com.brasilinterface.apis;

import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** BNDES Dados Abertos CKAN v3 catalog client (spec domain {@code bndes}). */
public final class Bndes {
  private static final String FN_SEARCH = "bndes.searchDatasets";
  private static final String FN_GET = "bndes.getDataset";
  private static final String BASE = "https://dadosabertos.bndes.gov.br";
  private static final long PAGE_SIZE = 20L;
  private static final long MAX_WHOLE = (1L << 53) - 1L;
  private static final long MAX_PAGE = MAX_WHOLE / PAGE_SIZE;
  private static final Pattern UNRESERVED = Pattern.compile("[A-Za-z0-9._~-]");

  private Bndes() {}

  /** Search parameters for BNDES CKAN datasets (bndes.R1). */
  public record BndesDatasetSearchQuery(String query, @Nullable Long page) {}

  /** One dataset summary returned by {@link #searchDatasets} (bndes.R4). */
  public record BndesDatasetSummary(
      String id,
      String name,
      String title,
      Optional<String> notes,
      Optional<String> link,
      Optional<String> organization,
      Optional<String> modifiedAt,
      long resourceCount) {}

  /** One page of dataset search results (bndes.R4). */
  public record BndesDatasetPage(List<BndesDatasetSummary> items, boolean hasMore) {}

  /** One resource inside a {@link BndesDataset} (bndes.R5). */
  public record BndesDatasetResource(
      String id,
      String name,
      String format,
      Optional<String> resourceLink,
      Optional<String> description,
      Optional<Long> size,
      Optional<String> lastModified) {}

  /** Full dataset metadata returned by {@link #getDataset} (bndes.R5). */
  public record BndesDataset(
      String id,
      String name,
      String title,
      Optional<String> notes,
      Optional<String> link,
      Optional<String> organization,
      Optional<String> licenseTitle,
      Optional<String> modifiedAt,
      List<String> tags,
      List<BndesDatasetResource> resources) {}

  /** Search public datasets in the BNDES CKAN v3 catalog (20 per page). */
  public static BndesDatasetPage searchDatasets(@Nullable BndesDatasetSearchQuery query) {
    return searchDatasets(query, ClientOptions.builder().build());
  }

  /** As {@link #searchDatasets(BndesDatasetSearchQuery)}, with client options checked first. */
  public static BndesDatasetPage searchDatasets(
      @Nullable BndesDatasetSearchQuery query, ClientOptions options) {
    Http.Client client = Http.clientOf(FN_SEARCH, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(FN_SEARCH, "query", "bndes.R1", FN_SEARCH + ": query is null");
    }
    String text = cleanText(FN_SEARCH, "query", "bndes.R1", query.query(), false);
    long page = query.page() == null ? 1L : query.page();
    if (page < 1L || page > MAX_PAGE) {
      throw Http.invalidArgument(FN_SEARCH, "page", "bndes.R1", FN_SEARCH + ": page out of range");
    }
    long start = (page - 1L) * PAGE_SIZE;
    String path =
        "/api/3/action/package_search?q="
            + encodeValue(text)
            + "&rows="
            + PAGE_SIZE
            + "&start="
            + start;
    Object body = Http.getJsonKeepingNumbers(client, path, "C-ERR-2");
    Item result = envelopeResult(FN_SEARCH, body);
    long count = wholeOf(FN_SEARCH, result, "count");
    List<BndesDatasetSummary> items =
        result.items("results").stream().map(Bndes::summaryOf).toList();
    return new BndesDatasetPage(items, start + items.size() < count);
  }

  /** Fetch metadata and resources for a BNDES dataset by slug or UUID; empty on HTTP 404. */
  public static Optional<BndesDataset> getDataset(@Nullable String name) {
    return getDataset(name, ClientOptions.builder().build());
  }

  /** As {@link #getDataset(String)}, with client options checked first. */
  public static Optional<BndesDataset> getDataset(@Nullable String name, ClientOptions options) {
    Http.Client client = Http.clientOf(FN_GET, BASE, options);
    String text = cleanText(FN_GET, "name", "bndes.R2", name, true);
    String path = "/api/3/action/package_show?id=" + encodeValue(text);
    Http.Reply reply = Http.get(client, path, null);
    if (reply.status() == 404) {
      return Optional.empty();
    }
    Item result = envelopeResult(FN_GET, Json.parseKeepingNumbers(reply.text()));
    List<String> tags = result.items("tags").stream().map(t -> t.text("name")).toList();
    List<BndesDatasetResource> resources =
        result.items("resources").stream().map(Bndes::resourceOf).toList();
    return Optional.of(
        new BndesDataset(
            result.text("id"),
            result.text("name"),
            result.text("title"),
            result.optText("notes"),
            optLink(result, "url"),
            orgTitle(result),
            result.optText("license_title"),
            result.optText("metadata_modified"),
            tags,
            resources));
  }

  private static String cleanText(
      String fn, String field, String rule, @Nullable String value, boolean asInput) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(fn, field, rule, fn + ": " + field + " is over 256 code points");
    }
    if (value == null || !Text.wellFormed(value)) {
      if (asInput) {
        throw Http.invalidInput(fn, field, rule, fn + ": " + field + " is not valid text");
      }
      throw Http.invalidArgument(fn, field, rule, fn + ": " + field + " is not valid text");
    }
    String text = Text.trimmed(value);
    if (text.isEmpty()) {
      throw Http.invalidArgument(fn, field, rule, fn + ": " + field + " is empty");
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

  private static Item envelopeResult(String fn, Object body) {
    if (!(body instanceof java.util.Map<?, ?> map)) {
      throw Http.mismatch(fn);
    }
    if (!Boolean.TRUE.equals(map.get("success"))) {
      throw Http.mismatch(fn);
    }
    Object res = map.get("result");
    if (!(res instanceof java.util.Map<?, ?>)) {
      throw Http.mismatch(fn);
    }
    return new Item(fn, res);
  }

  private static Optional<String> optLink(Item item, String key) {
    return item.optText(key).filter(s -> !s.isEmpty());
  }

  private static Optional<String> orgTitle(Item item) {
    return item.optItem("organization").map(org -> org.text("title"));
  }

  private static long wholeOf(String fn, Item item, String key) {
    return item.optWhole(key).orElseThrow(() -> Http.mismatch(fn));
  }

  private static BndesDatasetSummary summaryOf(Item item) {
    return new BndesDatasetSummary(
        item.text("id"),
        item.text("name"),
        item.text("title"),
        item.optText("notes"),
        optLink(item, "url"),
        orgTitle(item),
        item.optText("metadata_modified"),
        wholeOf(FN_SEARCH, item, "num_resources"));
  }

  private static BndesDatasetResource resourceOf(Item item) {
    return new BndesDatasetResource(
        item.text("id"),
        item.text("name"),
        item.text("format"),
        optLink(item, "url"),
        item.optText("description"),
        item.optWhole("size"),
        item.optText("last_modified"));
  }
}
