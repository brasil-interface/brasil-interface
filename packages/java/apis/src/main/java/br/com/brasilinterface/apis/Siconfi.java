package br.com.brasilinterface.apis;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10). */
public final class Siconfi {
  private static final String BASE = "https://apidatalake.tesouro.gov.br";
  private static final String PREFIX = "/ords/siconfi/tt";
  private static final int MAX_PAGES = 20;
  private static final long YEAR_MIN = 1;
  private static final long YEAR_MAX = 9999;
  private static final long ENTITY_MIN = 1;
  private static final long ENTITY_MAX = 9_999_999;
  private static final long RREO_MAX = 6;
  private static final long RGF_Q_MAX = 3;
  private static final long RGF_S_MAX = 2;
  private static final Set<String> POWERS = Set.of("E", "L", "J", "M", "D");
  private static final Pattern UNRESERVED = Pattern.compile("[A-Za-z0-9._~-]");

  private static final String FN_ENTITIES = "siconfi.listEntities";
  private static final String FN_RREO = "siconfi.getRreo";
  private static final String FN_RGF = "siconfi.getRgf";
  private static final String FN_DCA = "siconfi.getDca";

  private Siconfi() {}

  /** Input record for {@code /rreo} (siconfi.R4, siconfi.R7). */
  public record RreoQuery(
      long year,
      long period,
      long entityCode,
      Optional<StatementType> statementType,
      Optional<String> annex) {}

  /** Input record for {@code /rgf} (siconfi.R5, siconfi.R7). */
  public record RgfQuery(
      long year,
      long period,
      long entityCode,
      @Nullable String power,
      Optional<Periodicity> periodicity,
      Optional<StatementType> statementType,
      Optional<String> annex) {}

  /** Input record for {@code /dca} (siconfi.R6, siconfi.R7). */
  public record DcaQuery(long year, long entityCode, Optional<String> annex) {}

  /** One federative entity from {@code /entes} (siconfi.R3). */
  public record SiconfiEntity(
      long ibgeCode,
      String name,
      boolean isCapital,
      String region,
      Optional<String> uf,
      String sphere,
      long year,
      long population,
      String cnpj) {}

  /** One row from {@code /rreo} (siconfi.R4). */
  public record RreoEntry(
      long year,
      String statementType,
      long period,
      String periodicity,
      String institution,
      long ibgeCode,
      String uf,
      long population,
      String annex,
      String sphere,
      String label,
      String column,
      String accountCode,
      String account,
      String value) {}

  /** One row from {@code /rgf} (siconfi.R5). */
  public record RgfEntry(
      long year,
      long period,
      String periodicity,
      String institution,
      long ibgeCode,
      String uf,
      String power,
      long population,
      String annex,
      String sphere,
      String label,
      String column,
      String accountCode,
      String account,
      String value) {}

  /** One row from {@code /dca} (siconfi.R6). */
  public record DcaEntry(
      long year,
      String institution,
      long ibgeCode,
      String uf,
      String annex,
      String label,
      String column,
      String accountCode,
      String account,
      String value,
      long population) {}

  /** Lists all federative entities registered in SICONFI ({@code /entes}). */
  public static List<SiconfiEntity> listEntities() {
    return listEntities(ClientOptions.builder().build());
  }

  /** Lists all federative entities registered in SICONFI with client options. */
  public static List<SiconfiEntity> listEntities(ClientOptions options) {
    Http.Client client = Http.clientOf(FN_ENTITIES, BASE, options);
    return fetchAll(client, FN_ENTITIES, PREFIX + "/entes").stream()
        .map(Siconfi::entityOf)
        .toList();
  }

  /** Queries rows from the Summary Budget Execution Report ({@code /rreo}). */
  public static List<RreoEntry> getRreo(RreoQuery query) {
    return getRreo(query, ClientOptions.builder().build());
  }

  /** Queries rows from the Summary Budget Execution Report ({@code /rreo}) with client options. */
  public static List<RreoEntry> getRreo(RreoQuery query, ClientOptions options) {
    Http.Client client = Http.clientOf(FN_RREO, BASE, options);
    long y = wholeArg(FN_RREO, "year", "siconfi.R4", query.year(), YEAR_MIN, YEAR_MAX);
    long p = wholeArg(FN_RREO, "period", "siconfi.R4", query.period(), 1, RREO_MAX);
    long e =
        wholeArg(FN_RREO, "entityCode", "siconfi.R4", query.entityCode(), ENTITY_MIN, ENTITY_MAX);
    StatementType stmtType = query.statementType().orElse(StatementType.STANDARD);
    String annex = annexOpt(FN_RREO, query.annex().orElse(null));
    String stmt = stmtType == StatementType.SIMPLIFIED ? "RREO Simplificado" : "RREO";
    String path =
        PREFIX
            + "/rreo?an_exercicio="
            + y
            + "&nr_periodo="
            + p
            + "&co_tipo_demonstrativo="
            + encodeValue(stmt)
            + "&id_ente="
            + e;
    if (annex != null) {
      path += "&no_anexo=" + encodeValue(annex);
    }
    return fetchAll(client, FN_RREO, path).stream().map(Siconfi::rreoOf).toList();
  }

  /** Queries rows from the Fiscal Management Report ({@code /rgf}). */
  public static List<RgfEntry> getRgf(RgfQuery query) {
    return getRgf(query, ClientOptions.builder().build());
  }

  /** Queries rows from the Fiscal Management Report ({@code /rgf}) with client options. */
  public static List<RgfEntry> getRgf(RgfQuery query, ClientOptions options) {
    Http.Client client = Http.clientOf(FN_RGF, BASE, options);
    Periodicity periodicity = query.periodicity().orElse(Periodicity.QUADRIMESTRAL);
    boolean semestral = periodicity == Periodicity.SEMESTRAL;
    String per = semestral ? "S" : "Q";
    long periodMax = semestral ? RGF_S_MAX : RGF_Q_MAX;
    long y = wholeArg(FN_RGF, "year", "siconfi.R5", query.year(), YEAR_MIN, YEAR_MAX);
    long p = wholeArg(FN_RGF, "period", "siconfi.R5", query.period(), 1, periodMax);
    long e =
        wholeArg(FN_RGF, "entityCode", "siconfi.R5", query.entityCode(), ENTITY_MIN, ENTITY_MAX);
    String pw = powerArg(query.power());
    StatementType stmtType = query.statementType().orElse(StatementType.STANDARD);
    String stmt = stmtType == StatementType.SIMPLIFIED ? "RGF Simplificado" : "RGF";
    String annex = annexOpt(FN_RGF, query.annex().orElse(null));
    String path =
        PREFIX
            + "/rgf?an_exercicio="
            + y
            + "&in_periodicidade="
            + per
            + "&nr_periodo="
            + p
            + "&co_tipo_demonstrativo="
            + encodeValue(stmt)
            + "&co_poder="
            + pw
            + "&id_ente="
            + e;
    if (annex != null) {
      path += "&no_anexo=" + encodeValue(annex);
    }
    return fetchAll(client, FN_RGF, path).stream().map(Siconfi::rgfOf).toList();
  }

  /** Queries rows from the Annual Accounts Statement ({@code /dca}). */
  public static List<DcaEntry> getDca(DcaQuery query) {
    return getDca(query, ClientOptions.builder().build());
  }

  /** Queries rows from the Annual Accounts Statement ({@code /dca}) with client options. */
  public static List<DcaEntry> getDca(DcaQuery query, ClientOptions options) {
    Http.Client client = Http.clientOf(FN_DCA, BASE, options);
    long y = wholeArg(FN_DCA, "year", "siconfi.R6", query.year(), YEAR_MIN, YEAR_MAX);
    long e =
        wholeArg(FN_DCA, "entityCode", "siconfi.R6", query.entityCode(), ENTITY_MIN, ENTITY_MAX);
    String annex = annexOpt(FN_DCA, query.annex().orElse(null));
    String path = PREFIX + "/dca?an_exercicio=" + y + "&id_ente=" + e;
    if (annex != null) {
      path += "&no_anexo=" + encodeValue(annex);
    }
    return fetchAll(client, FN_DCA, path).stream().map(Siconfi::dcaOf).toList();
  }

  private static BrasilInterfaceApiException upstream(String fn, String rule, String message) {
    return new BrasilInterfaceApiException(
        ApiErrorKind.UPSTREAM, fn, rule, fn + ": " + message, Optional.empty(), Optional.empty());
  }

  private static List<Item> fetchAll(Http.Client client, String fn, String path) {
    List<Item> out = new ArrayList<>();
    int offset = 0;
    String sep = path.contains("?") ? "&" : "?";
    for (int page = 0; page < MAX_PAGES; page++) {
      String pagePath = offset == 0 ? path : path + sep + "offset=" + offset;
      Object body = Http.getJsonKeepingNumbers(client, pagePath, "siconfi.R9");
      if (!(body instanceof Map<?, ?> map)) {
        throw upstream(fn, "siconfi.R2", "reply is not an object");
      }
      Object hasMoreRaw = map.get("hasMore");
      if (!map.containsKey("items") || !(hasMoreRaw instanceof Boolean hasMore)) {
        throw upstream(fn, "siconfi.R2", "reply missing items or hasMore");
      }
      List<Item> items = new Item(fn, body).items("items");
      if (hasMore && items.isEmpty()) {
        throw upstream(fn, "siconfi.R2", "empty page with hasMore=true");
      }
      out.addAll(items);
      if (!hasMore) {
        return out;
      }
      offset += items.size();
    }
    throw upstream(fn, "siconfi.R2", "too many pages");
  }

  private static long wholeArg(String fn, String field, String rule, long value, long lo, long hi) {
    if (value < lo || value > hi) {
      throw Http.invalidArgument(
          fn, field, rule, fn + ": " + field + " must be between " + lo + " and " + hi);
    }
    return value;
  }

  private static @Nullable String annexOpt(String fn, @Nullable String value) {
    if (value == null) {
      return null;
    }
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(fn, "annex", "siconfi.R7", fn + ": annex is over 256 code points");
    }
    if (!Text.wellFormed(value)) {
      throw Http.invalidArgument(fn, "annex", "siconfi.R7", fn + ": annex must be valid text");
    }
    String text = Text.trimmed(value);
    if (text.isEmpty()) {
      throw Http.invalidArgument(fn, "annex", "siconfi.R7", fn + ": annex is empty");
    }
    return text;
  }

  private static String powerArg(@Nullable String value) {
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(
          FN_RGF, "power", "siconfi.R5", FN_RGF + ": power is over 256 code points");
    }
    if (value == null || !Text.wellFormed(value)) {
      throw Http.invalidArgument(
          FN_RGF, "power", "siconfi.R5", FN_RGF + ": power is not valid text");
    }
    String text = Text.trimmed(value).toUpperCase(Locale.ROOT);
    if (text.length() != 1 || !POWERS.contains(text)) {
      throw Http.invalidArgument(
          FN_RGF, "power", "siconfi.R5", FN_RGF + ": power must be E, L, J, M or D");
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

  private static long count(String fn, Item row, String key) {
    return row.optWhole(key).orElseThrow(() -> Http.mismatch(fn));
  }

  private static boolean capitalOf(String raw) {
    String text = Text.trimmed(raw);
    if ("1".equals(text)) {
      return true;
    }
    if ("0".equals(text)) {
      return false;
    }
    throw upstream(FN_ENTITIES, "siconfi.R3", "invalid capital flag");
  }

  private static SiconfiEntity entityOf(Item row) {
    return new SiconfiEntity(
        count(FN_ENTITIES, row, "cod_ibge"),
        row.text("ente"),
        capitalOf(row.text("capital")),
        row.text("regiao"),
        row.optText("uf"),
        row.text("esfera"),
        count(FN_ENTITIES, row, "exercicio"),
        count(FN_ENTITIES, row, "populacao"),
        row.text("cnpj"));
  }

  private static RreoEntry rreoOf(Item row) {
    return new RreoEntry(
        count(FN_RREO, row, "exercicio"),
        row.text("demonstrativo"),
        count(FN_RREO, row, "periodo"),
        row.text("periodicidade"),
        row.text("instituicao"),
        count(FN_RREO, row, "cod_ibge"),
        row.text("uf"),
        count(FN_RREO, row, "populacao"),
        row.text("anexo"),
        row.text("esfera"),
        row.text("rotulo"),
        row.text("coluna"),
        row.text("cod_conta"),
        row.text("conta"),
        row.decimal("valor"));
  }

  private static RgfEntry rgfOf(Item row) {
    return new RgfEntry(
        count(FN_RGF, row, "exercicio"),
        count(FN_RGF, row, "periodo"),
        row.text("periodicidade"),
        row.text("instituicao"),
        count(FN_RGF, row, "cod_ibge"),
        row.text("uf"),
        row.text("co_poder"),
        count(FN_RGF, row, "populacao"),
        row.text("anexo"),
        row.text("esfera"),
        row.text("rotulo"),
        row.text("coluna"),
        row.text("cod_conta"),
        row.text("conta"),
        row.decimal("valor"));
  }

  private static DcaEntry dcaOf(Item row) {
    return new DcaEntry(
        count(FN_DCA, row, "exercicio"),
        row.text("instituicao"),
        count(FN_DCA, row, "cod_ibge"),
        row.text("uf"),
        row.text("anexo"),
        row.text("rotulo"),
        row.text("coluna"),
        row.text("cod_conta"),
        row.text("conta"),
        row.decimal("valor"),
        count(FN_DCA, row, "populacao"));
  }
}
