package br.com.brasilinterface.apis;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** IBGE SIDRA aggregate tables client (spec domain {@code ibgeSidra}). */
public final class IbgeSidra {
  private static final String FN = "ibgeSidra.query";
  private static final String BASE = "https://apisidra.ibge.gov.br";
  private static final int MAX_CLASSIFICATIONS = 10;
  private static final int MAX_INDEX_DIGITS = 10;
  private static final String HEADER_NC = "Nível Territorial (Código)";
  private static final String HEADER_V = "Valor";
  private static final Pattern DIGITS = Pattern.compile("^[0-9]+$");
  private static final Pattern TERRITORY = Pattern.compile("^(?:all|[0-9]+(?:[,-][0-9]+)*)$");
  private static final Pattern VARIABLE = Pattern.compile("^(?:all|allxp|[0-9]+(?:,[0-9]+)*)$");
  private static final Pattern PERIOD =
      Pattern.compile("^(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)$");
  private static final Pattern DECIMAL = Pattern.compile("^-?[0-9]+(?:\\.[0-9]+)?$");
  private static final Pattern RANGE_CODE = Pattern.compile("^[A-WY-Z]$");
  private static final Pattern DIM_NAME = Pattern.compile("^D0*([1-9][0-9]*|0)N$");
  private static final Map<String, String> SPECIAL_MARKS =
      Map.of(
          "-", "zero",
          "..", "not_applicable",
          "...", "not_available",
          "X", "suppressed");

  private IbgeSidra() {}

  /** One classification filter passed in {@link SidraQuery#classifications()}. */
  public record SidraClassificationFilter(@Nullable String id, @Nullable String categories) {}

  /** Query parameters for an IBGE SIDRA aggregate table ({@code ibgeSidra.R1}, {@code R2}). */
  public record SidraQuery(
      @Nullable String table,
      @Nullable String territoryLevel,
      @Nullable String territory,
      @Nullable String variable,
      @Nullable String period,
      Optional<List<SidraClassificationFilter>> classifications) {}

  /** One classification dimension returned on a SIDRA data row ({@code ibgeSidra.R4}). */
  public record SidraCategory(String classification, String code, String name) {}

  /** One data row returned by IBGE SIDRA ({@code ibgeSidra.R4}, {@code R5}). */
  public record SidraValue(
      String levelCode,
      String levelName,
      String territoryCode,
      String territoryName,
      String variableCode,
      String variableName,
      String periodCode,
      String periodName,
      Optional<String> unitCode,
      Optional<String> unitName,
      List<SidraCategory> classifications,
      Optional<String> value,
      Optional<String> status,
      Optional<String> rangeCode) {}

  private record Slot(int index, String label) {}

  /** Queries an IBGE SIDRA aggregate table with default client options. */
  public static List<SidraValue> query(@Nullable SidraQuery query) {
    return query(query, ClientOptions.builder().build());
  }

  /**
   * Queries an IBGE SIDRA aggregate table with custom client options. Live API enforces a limit of
   * 100,000 values per request and returns HTTP 400 ({@code invalid_input}) when exceeded.
   */
  public static List<SidraValue> query(@Nullable SidraQuery query, ClientOptions options) {
    final Http.Client client = Http.clientOf(FN, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(FN, "query", "ibgeSidra.R1", FN + ": query must be an object");
    }
    String table = checkText("table", query.table(), DIGITS);
    String level = checkText("territoryLevel", query.territoryLevel(), DIGITS);
    String territory = checkText("territory", query.territory(), TERRITORY);
    String variable = checkText("variable", query.variable(), VARIABLE);
    String period = checkText("period", query.period(), PERIOD);
    List<SidraClassificationFilter> filters = query.classifications().orElse(List.of());
    if (filters.size() > MAX_CLASSIFICATIONS) {
      throw Http.invalidArgument(
          FN,
          "classifications",
          "ibgeSidra.R2",
          FN + ": classifications accepts at most " + MAX_CLASSIFICATIONS + " entries");
    }
    String encodedPeriod = period.replace(" ", "%20");
    StringBuilder path =
        new StringBuilder("/values/t/")
            .append(table)
            .append("/n")
            .append(level)
            .append('/')
            .append(territory)
            .append("/v/")
            .append(variable)
            .append("/p/")
            .append(encodedPeriod);
    for (@Nullable SidraClassificationFilter filter : filters) {
      if (filter == null) {
        throw Http.invalidArgument(
            FN, "classifications", "ibgeSidra.R1", FN + ": entry must be an object");
      }
      String cid = checkText("id", filter.id(), DIGITS);
      String cats = checkText("categories", filter.categories(), TERRITORY);
      path.append("/c").append(cid).append('/').append(cats);
    }
    Object body = Http.getJson(client, path.toString(), new Http.Refusal("query", "ibgeSidra.R6"));
    return parseBody(body);
  }

  private static String checkText(String field, @Nullable String value, Pattern pattern) {
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidArgument(
          FN, field, "ibgeSidra.R1", FN + ": " + field + " must be valid text");
    }
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(
          FN, field, "ibgeSidra.R1", FN + ": " + field + " is over 256 code points");
    }
    String text = Text.trimmed(value);
    if (text.isEmpty()) {
      throw Http.invalidArgument(FN, field, "ibgeSidra.R1", FN + ": " + field + " is empty");
    }
    if (!pattern.matcher(text).matches()) {
      throw Http.invalidArgument(
          FN, field, "ibgeSidra.R2", FN + ": " + field + " has an invalid SIDRA value");
    }
    return text;
  }

  private static String reqStr(Map<?, ?> row, String key) {
    Object value = row.get(key);
    if (value instanceof String s) {
      return s;
    }
    throw Http.mismatch(FN);
  }

  private static Optional<String> optStr(Map<?, ?> row, String key) {
    Object value = row.get(key);
    if (value == null || value == Json.NONE) {
      return Optional.empty();
    }
    if (value instanceof String s) {
      return s.isEmpty() ? Optional.empty() : Optional.of(s);
    }
    throw Http.mismatch(FN);
  }

  private static List<Slot> classificationSlots(Map<?, ?> header) {
    List<Slot> slots = new ArrayList<>();
    for (Map.Entry<?, ?> entry : header.entrySet()) {
      Matcher matcher = DIM_NAME.matcher(String.valueOf(entry.getKey()));
      if (!matcher.matches()) {
        continue;
      }
      String digits = matcher.group(1);
      // An index over the range is the largest one, which no row has.
      int index = digits.length() < MAX_INDEX_DIGITS ? Integer.parseInt(digits) : Integer.MAX_VALUE;
      if (index < 4) {
        continue;
      }
      if (!(entry.getValue() instanceof String label)) {
        throw Http.mismatch(FN);
      }
      slots.add(new Slot(index, label));
    }
    slots.sort(Comparator.comparingInt(Slot::index));
    return slots;
  }

  private static List<SidraValue> parseBody(Object body) {
    if (!(body instanceof List<?> rows) || rows.isEmpty()) {
      throw Http.mismatch(FN);
    }
    if (!(rows.get(0) instanceof Map<?, ?> header)
        || !HEADER_NC.equals(header.get("NC"))
        || !HEADER_V.equals(header.get("V"))) {
      throw Http.mismatch(FN);
    }
    List<Slot> slots = classificationSlots(header);
    List<SidraValue> out = new ArrayList<>(rows.size() - 1);
    for (int i = 1; i < rows.size(); i++) {
      if (!(rows.get(i) instanceof Map<?, ?> row)) {
        throw Http.mismatch(FN);
      }
      String rawV = reqStr(row, "V");
      String mark = SPECIAL_MARKS.get(rawV);
      Optional<String> value;
      Optional<String> status;
      Optional<String> rangeCode;
      if (mark != null) {
        value = Optional.empty();
        status = Optional.of(mark);
        rangeCode = Optional.empty();
      } else if (RANGE_CODE.matcher(rawV).matches()) {
        value = Optional.empty();
        status = Optional.of("range");
        rangeCode = Optional.of(rawV);
      } else if (DECIMAL.matcher(rawV).matches()) {
        value = Optional.of(rawV);
        status = Optional.empty();
        rangeCode = Optional.empty();
      } else {
        throw Http.mismatch(FN);
      }
      List<SidraCategory> classifications = new ArrayList<>(slots.size());
      for (Slot slot : slots) {
        classifications.add(
            new SidraCategory(
                slot.label(),
                reqStr(row, "D" + slot.index() + "C"),
                reqStr(row, "D" + slot.index() + "N")));
      }
      out.add(
          new SidraValue(
              reqStr(row, "NC"),
              reqStr(row, "NN"),
              reqStr(row, "D1C"),
              reqStr(row, "D1N"),
              reqStr(row, "D2C"),
              reqStr(row, "D2N"),
              reqStr(row, "D3C"),
              reqStr(row, "D3N"),
              optStr(row, "MC"),
              optStr(row, "MN"),
              classifications,
              value,
              status,
              rangeCode));
    }
    return out;
  }
}
