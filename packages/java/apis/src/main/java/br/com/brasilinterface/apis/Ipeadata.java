package br.com.brasilinterface.apis;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** IPEADATA OData v4 client: series metadata and observations (spec domain {@code ipeadata}). */
public final class Ipeadata {
  private static final String BASE = "https://www.ipeadata.gov.br";
  private static final String API_PREFIX = "/api/odata4";
  private static final int MAX_EXP = 324;
  private static final Pattern UNRESERVED = Pattern.compile("[A-Za-z0-9._~-]");
  private static final Pattern INT_TEXT = Pattern.compile("0|-?[1-9][0-9]*");
  private static final Pattern DATE_PREFIX =
      Pattern.compile("^([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\\z|T)");
  private static final String[] META_FIELDS = {
    "SERCODIGO",
    "SERNOME",
    "SERCOMENTARIO",
    "SERATUALIZACAO",
    "BASNOME",
    "FNTSIGLA",
    "FNTNOME",
    "FNTURL",
    "PERNOME",
    "UNINOME",
    "MULNOME",
    "SERSTATUS",
    "TEMCODIGO",
    "PAICODIGO",
    "SERNUMERICA"
  };
  private static final String[] VALUE_FIELDS = {
    "SERCODIGO", "VALDATA", "VALVALOR", "NIVNOME", "TERCODIGO"
  };

  private Ipeadata() {}

  /** Metadata record of one IPEADATA series (ipeadata.R3). */
  public record SeriesMetadata(
      String code,
      Optional<String> name,
      Optional<String> comment,
      Optional<String> updatedAt,
      Optional<String> base,
      Optional<String> sourceAcronym,
      Optional<String> sourceName,
      Optional<String> sourceUrl,
      Optional<String> frequency,
      Optional<String> unit,
      Optional<String> multiplier,
      Optional<String> status,
      long themeCode,
      Optional<String> countryCode,
      Optional<Boolean> numeric) {}

  /** One observation of an IPEADATA time series (ipeadata.R4). */
  public record SeriesValue(
      String code,
      String date,
      Optional<String> value,
      String territoryLevel,
      String territoryCode) {}

  /** Metadata of one series by code, or empty when not found (ipeadata.R3, R5). */
  public static Optional<SeriesMetadata> getMetadata(@Nullable String seriesCode) {
    return getMetadata(seriesCode, ClientOptions.builder().build());
  }

  /** As {@link #getMetadata(String)}, with client options. */
  public static Optional<SeriesMetadata> getMetadata(
      @Nullable String seriesCode, ClientOptions options) {
    String fn = "ipeadata.getMetadata";
    Http.Client client = Http.clientOf(fn, BASE, options);
    String path = API_PREFIX + "/Metadados('" + encodeLiteral(seriesCodeOf(fn, seriesCode)) + "')";
    List<Object> rows = fetchRows(fn, client, path);
    if (rows.isEmpty()) {
      return Optional.empty();
    }
    if (rows.size() != 1) {
      throw Http.mismatch(fn);
    }
    return Optional.of(metadataOf(fn, rows.get(0)));
  }

  /** Every observation of one series by code, in service order (ipeadata.R4, R5). */
  public static List<SeriesValue> getValues(@Nullable String seriesCode) {
    return getValues(seriesCode, ClientOptions.builder().build());
  }

  /** As {@link #getValues(String)}, with client options. */
  public static List<SeriesValue> getValues(@Nullable String seriesCode, ClientOptions options) {
    String fn = "ipeadata.getValues";
    Http.Client client = Http.clientOf(fn, BASE, options);
    String path =
        API_PREFIX
            + "/ValoresSerie(SERCODIGO='"
            + encodeLiteral(seriesCodeOf(fn, seriesCode))
            + "')";
    List<Object> rows = fetchRows(fn, client, path);
    List<SeriesValue> out = new ArrayList<>(rows.size());
    for (Object row : rows) {
      out.add(valueOf(fn, row));
    }
    return out;
  }

  private static List<Object> fetchRows(String fn, Http.Client client, String path) {
    Object body = Http.getJsonKeepingNumbers(client, path, "ipeadata.R6");
    if (!(body instanceof Map<?, ?> map) || !(map.get("value") instanceof List<?> list)) {
      throw Http.mismatch(fn);
    }
    return new ArrayList<>(list);
  }

  private static String seriesCodeOf(String fn, @Nullable String value) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(
          fn, "seriesCode", "ipeadata.R1", fn + ": seriesCode is over 256 code points");
    }
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidInput(
          fn, "seriesCode", "ipeadata.R1", fn + ": seriesCode is not valid text");
    }
    String text = Text.trimmed(value);
    if (text.isEmpty()) {
      throw Http.invalidArgument(fn, "seriesCode", "ipeadata.R1", fn + ": seriesCode is empty");
    }
    return text;
  }

  private static String encodeLiteral(String text) {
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

  private static Map<?, ?> requireFields(String fn, Object raw, String[] keys) {
    if (!(raw instanceof Map<?, ?> map)) {
      throw Http.mismatch(fn);
    }
    for (String key : keys) {
      if (!map.containsKey(key)) {
        throw Http.mismatch(fn);
      }
    }
    return map;
  }

  private static Optional<Boolean> optBool(String fn, Map<?, ?> map, String key) {
    Object value = map.get(key);
    if (value == Json.NONE) {
      return Optional.empty();
    }
    if (value instanceof Boolean b) {
      return Optional.of(b);
    }
    throw Http.mismatch(fn);
  }

  private static long reqInt32(String fn, Item item, String key) {
    String text = item.decimal(key);
    if (!INT_TEXT.matcher(text).matches() || text.length() > 11) {
      throw Http.mismatch(fn);
    }
    long n = Long.parseLong(text);
    if (n < Integer.MIN_VALUE || n > Integer.MAX_VALUE) {
      throw Http.mismatch(fn);
    }
    return n;
  }

  private static String isoDatePrefix(String fn, Item item, String key) {
    String raw = item.text(key);
    Matcher m = DATE_PREFIX.matcher(raw);
    if (!m.find()) {
      throw Http.mismatch(fn);
    }
    String day = m.group(1);
    if (BcbSgs.dayOf(day).isEmpty()) {
      throw Http.mismatch(fn);
    }
    return day;
  }

  private static Optional<String> plainDecimal(String fn, Map<?, ?> map, String key) {
    Object value = map.get(key);
    if (value == Json.NONE) {
      return Optional.empty();
    }
    if (!(value instanceof Json.NumberText number)) {
      throw Http.mismatch(fn);
    }
    String text = number.text();
    int expIndex = Math.max(text.indexOf('e'), text.indexOf('E'));
    int exp = 0;
    if (expIndex >= 0) {
      String expStr = text.substring(expIndex + 1);
      String expDigits =
          expStr.startsWith("+") || expStr.startsWith("-") ? expStr.substring(1) : expStr;
      if (expDigits.replaceFirst("^0+", "").length() > 4) {
        throw Http.mismatch(fn);
      }
      exp = Integer.parseInt(expStr);
      if (exp < -MAX_EXP || exp > MAX_EXP) {
        throw Http.mismatch(fn);
      }
    }
    return Optional.of(plain(expIndex < 0 ? text : text.substring(0, expIndex), exp));
  }

  /** The number with no exponent and no spare zeros. BigDecimal takes minutes for a long one. */
  private static String plain(String number, int exp) {
    String sign = number.startsWith("-") ? "-" : "";
    int dot = number.indexOf('.');
    String digits = number.substring(sign.length()).replace(".", "");
    int point = (dot < 0 ? number.length() : dot) - sign.length() + exp;
    digits = "0".repeat(Math.max(0, -point)) + digits;
    point = Math.max(0, point);
    digits += "0".repeat(Math.max(0, point - digits.length()));
    int start = 0;
    while (start < point && digits.charAt(start) == '0') {
      start++;
    }
    int end = digits.length();
    while (end > point && digits.charAt(end - 1) == '0') {
      end--;
    }
    String whole = start == point ? "0" : digits.substring(start, point);
    String result = end == point ? whole : whole + "." + digits.substring(point, end);
    return "0".equals(result) ? "0" : sign + result;
  }

  private static SeriesMetadata metadataOf(String fn, Object raw) {
    Map<?, ?> map = requireFields(fn, raw, META_FIELDS);
    Item item = new Item(fn, raw);
    return new SeriesMetadata(
        item.text("SERCODIGO"),
        item.optText("SERNOME"),
        item.optText("SERCOMENTARIO"),
        item.optText("SERATUALIZACAO"),
        item.optText("BASNOME"),
        item.optText("FNTSIGLA"),
        item.optText("FNTNOME"),
        item.optText("FNTURL"),
        item.optText("PERNOME"),
        item.optText("UNINOME"),
        item.optText("MULNOME"),
        item.optText("SERSTATUS"),
        reqInt32(fn, item, "TEMCODIGO"),
        item.optText("PAICODIGO"),
        optBool(fn, map, "SERNUMERICA"));
  }

  private static SeriesValue valueOf(String fn, Object raw) {
    Map<?, ?> map = requireFields(fn, raw, VALUE_FIELDS);
    Item item = new Item(fn, raw);
    return new SeriesValue(
        item.text("SERCODIGO"),
        isoDatePrefix(fn, item, "VALDATA"),
        plainDecimal(fn, map, "VALVALOR"),
        item.text("NIVNOME"),
        item.text("TERCODIGO"));
  }
}
