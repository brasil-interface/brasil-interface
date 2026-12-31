package br.com.brasilinterface.apis;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** TCU Open Data: public rulings and debarred legal entities (spec domain {@code tcu}). */
public final class Tcu {
  private static final String FN_RULINGS = "tcu.listRulings";
  private static final String FN_DEBARRED = "tcu.listDebarredCompanies";
  private static final String RULINGS_BASE = "https://dados-abertos.apps.tcu.gov.br";
  private static final String RULINGS_PATH = "/api/acordao/recupera-acordaos";
  private static final String DEBARRED_BASE = "https://certidoes.apps.tcu.gov.br";
  private static final String DEBARRED_PATH = "/api/publico/responsaveis-inidoneos";
  private static final long MAX_OFFSET = 9_007_199_254_740_991L;
  private static final long MAX_LIMIT = 100L;
  private static final Pattern BR_DATE = Pattern.compile("^([0-9]{2})/([0-9]{2})/([0-9]{4})$");

  private Tcu() {}

  /** One public TCU ruling (acórdão, tcu.R3). */
  public record Ruling(
      String key,
      String type,
      String year,
      String title,
      String number,
      Optional<String> minutesNumber,
      String panel,
      String sessionDate,
      String rapporteur,
      String status,
      Optional<String> summary,
      Optional<String> file,
      Optional<String> pdf,
      Optional<String> link) {}

  /** One debarred legal entity (CNPJ) sanctioned by TCU (tcu.R7). */
  public record DebarredCompany(
      String caseNumber,
      String name,
      Optional<String> cnpj,
      Optional<String> municipality,
      Optional<String> state,
      String rulingNumber,
      String rulingDate,
      String finalJudgmentDate,
      String sanctionEndDate,
      String deliberations,
      String tracking) {}

  /** List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9). */
  public static List<Ruling> listRulings(long offset, long limit) {
    return listRulings(offset, limit, ClientOptions.builder().build());
  }

  /** As {@link #listRulings(long, long)}, with the client options. */
  public static List<Ruling> listRulings(long offset, long limit, ClientOptions options) {
    Http.Client client = Http.clientOf(FN_RULINGS, RULINGS_BASE, options);
    if (offset < 0 || offset > MAX_OFFSET) {
      throw Http.invalidArgument(
          FN_RULINGS, "offset", "tcu.R1", FN_RULINGS + ": offset out of range");
    }
    if (limit < 1 || limit > MAX_LIMIT) {
      throw Http.invalidArgument(
          FN_RULINGS, "limit", "tcu.R2", FN_RULINGS + ": limit must be between 1 and 100");
    }
    String path = RULINGS_PATH + "?inicio=" + offset + "&quantidade=" + limit;
    Http.Reply reply = Http.get(client, path);
    if (reply.status() == 404) {
      throw Http.notFound(FN_RULINGS, "tcu.R5");
    }
    Object body = Json.parseOrNone(reply.text());
    if (!(body instanceof List<?> rows)) {
      throw Http.mismatch(FN_RULINGS);
    }
    return rows.stream().map(row -> rulingOf(new Item(FN_RULINGS, row))).toList();
  }

  /** List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8). */
  public static List<DebarredCompany> listDebarredCompanies() {
    return listDebarredCompanies(ClientOptions.builder().build());
  }

  /** As {@link #listDebarredCompanies()}, with the client options. */
  public static List<DebarredCompany> listDebarredCompanies(ClientOptions options) {
    Http.Client client = Http.clientOf(FN_DEBARRED, DEBARRED_BASE, options);
    Http.Reply reply = Http.post(client, DEBARRED_PATH, "{}");
    if (reply.status() == 404) {
      throw Http.notFound(FN_DEBARRED, "tcu.R8");
    }
    Object body = Json.parseOrNone(reply.text());
    if (!(body instanceof List<?> rows)) {
      throw Http.mismatch(FN_DEBARRED);
    }
    List<DebarredCompany> out = new ArrayList<>();
    for (Object raw : rows) {
      Item row = new Item(FN_DEBARRED, raw);
      if ("CNPJ".equals(row.text("tipoRegistro"))) {
        out.add(debarredOf(row));
      }
    }
    return List.copyOf(out);
  }

  private static String brDate(String fn, Item row, String field) {
    String raw = row.text(field);
    Matcher m = BR_DATE.matcher(raw);
    if (!m.matches()) {
      throw Http.mismatch(fn);
    }
    String iso = m.group(3) + "-" + m.group(2) + "-" + m.group(1);
    if (BcbSgs.dayOf(iso).isEmpty()) {
      throw Http.mismatch(fn);
    }
    return iso;
  }

  private static Ruling rulingOf(Item row) {
    return new Ruling(
        row.text("key"),
        row.text("tipo"),
        row.text("anoAcordao"),
        row.text("titulo"),
        row.text("numeroAcordao"),
        row.optText("numeroAta"),
        row.text("colegiado"),
        brDate(FN_RULINGS, row, "dataSessao"),
        row.text("relator"),
        row.text("situacao"),
        row.optText("sumario"),
        row.optText("urlArquivo"),
        row.optText("urlArquivoPdf"),
        row.optText("urlAcordao"));
  }

  private static DebarredCompany debarredOf(Item row) {
    return new DebarredCompany(
        row.text("numeroProcessoFormatado"),
        row.text("nome"),
        row.optText("numeroRegistro"),
        row.optText("municipio"),
        row.optText("uf"),
        row.text("numeroAcordaoFormatado"),
        brDate(FN_DEBARRED, row, "dataAcordao"),
        brDate(FN_DEBARRED, row, "dataTransitoEmJulgado"),
        brDate(FN_DEBARRED, row, "dataFinalSancao"),
        row.text("linkDeliberacoesProcesso"),
        row.text("linkAcompanhamentoProcesso"));
  }
}
