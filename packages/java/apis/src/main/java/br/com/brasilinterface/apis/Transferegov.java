package br.com.brasilinterface.apis;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.regex.Pattern;
import org.jspecify.annotations.Nullable;

/** TransfereGov special transfer action plans without bank data (transferegov.R1 to R8). */
public final class Transferegov {
  private static final String FN = "transferegov.listActionPlans";
  private static final String BASE = "https://api.transferegov.gestao.gov.br";
  private static final String PATH = "/transferenciasespeciais/plano_acao_especial";
  private static final int PAGE_SIZE = 100;
  private static final long YEAR_MIN = 2020;
  private static final long YEAR_MAX = 9999;
  private static final long PAGE_MAX = 1_000_000;
  private static final Pattern CNPJ = Pattern.compile("\\A[0-9A-Za-z]{12}[0-9]{2}\\z");
  private static final Pattern SEPARATORS = Pattern.compile("[./\\- ]");
  private static final String SELECT =
      "id_plano_acao,codigo_plano_acao,ano_plano_acao,modalidade_plano_acao,"
          + "situacao_plano_acao,cnpj_beneficiario_plano_acao,nome_beneficiario_plano_acao,"
          + "uf_beneficiario_plano_acao,nome_parlamentar_emenda_plano_acao,"
          + "ano_emenda_parlamentar_plano_acao,codigo_parlamentar_emenda_plano_acao,"
          + "sequencial_emenda_parlamentar_plano_acao,numero_emenda_parlamentar_plano_acao,"
          + "codigo_emenda_parlamentar_formatado_plano_acao,"
          + "codigo_descricao_areas_politicas_publicas_plano_acao,"
          + "descricao_programacao_orcamentaria_plano_acao,motivo_impedimento_plano_acao,"
          + "valor_custeio_plano_acao,valor_investimento_plano_acao,id_programa";

  private Transferegov() {}

  /** Filter and paging options for {@link #listActionPlans(ActionPlanQuery)} (DEC-666). */
  public record ActionPlanQuery(
      Optional<Long> year, Optional<String> beneficiaryCnpj, Optional<Long> page) {}

  /** One special transfer action plan without bank, branch or account fields (DEC-665). */
  public record ActionPlan(
      long id,
      String code,
      long year,
      String modality,
      String status,
      String beneficiaryCnpj,
      String beneficiaryName,
      String beneficiaryUf,
      String parliamentarianName,
      String amendmentYear,
      String parliamentarianCode,
      long amendmentSequence,
      String amendmentNumber,
      String amendmentFormattedCode,
      Optional<String> policyAreas,
      Optional<String> budgetDescription,
      Optional<String> impedimentReason,
      String currentExpenseAmount,
      String investmentAmount,
      long programId) {}

  /** One page of action plans with lookahead {@code hasMore} (DEC-667). */
  public record ActionPlanPage(List<ActionPlan> items, boolean hasMore) {}

  /** Lists special transfer action plans with default options. */
  public static ActionPlanPage listActionPlans(@Nullable ActionPlanQuery query) {
    return listActionPlans(query, ClientOptions.builder().build());
  }

  /** Lists special transfer action plans with client options. */
  public static ActionPlanPage listActionPlans(
      @Nullable ActionPlanQuery query, ClientOptions options) {
    final Http.Client client = Http.clientOf(FN, BASE, options);
    if (query == null) {
      throw Http.invalidArgument(FN, "query", "transferegov.R1", FN + ": query must be an object");
    }
    Optional<Long> year = query.year().map(v -> rangeOf("year", v, YEAR_MIN, YEAR_MAX));
    Optional<String> cnpj = query.beneficiaryCnpj().map(Transferegov::cnpjOf);
    final long page = query.page().map(v -> rangeOf("page", v, 1, PAGE_MAX)).orElse(1L);
    List<String> params = new ArrayList<>();
    params.add("select=" + SELECT);
    year.ifPresent(y -> params.add("ano_plano_acao=eq." + y));
    cnpj.ifPresent(c -> params.add("cnpj_beneficiario_plano_acao=eq." + c));
    params.add("order=id_plano_acao.asc");
    params.add("limit=" + (PAGE_SIZE + 1));
    params.add("offset=" + ((page - 1) * PAGE_SIZE));
    Object body =
        Http.getJsonKeepingNumbers(
            client, PATH + "?" + String.join("&", params), "transferegov.R6");
    if (!(body instanceof List<?> list)) {
      throw Http.mismatch(FN);
    }
    List<ActionPlan> rows = new ArrayList<>(list.size());
    for (Object raw : list) {
      rows.add(rowOf(new Item(FN, raw)));
    }
    boolean hasMore = rows.size() > PAGE_SIZE;
    List<ActionPlan> items = hasMore ? List.copyOf(rows.subList(0, PAGE_SIZE)) : List.copyOf(rows);
    return new ActionPlanPage(items, hasMore);
  }

  private static long rangeOf(String field, long value, long min, long max) {
    if (value < min || value > max) {
      throw Http.invalidArgument(FN, field, "transferegov.R1", FN + ": " + field + " out of range");
    }
    return value;
  }

  private static String cnpjOf(String value) {
    if (!Text.wellFormed(value)) {
      throw Http.invalidArgument(
          FN, "beneficiaryCnpj", "transferegov.R1", FN + ": beneficiaryCnpj is not valid text");
    }
    if (!Text.withinCap(value)) {
      throw Http.invalidArgument(
          FN,
          "beneficiaryCnpj",
          "transferegov.R1",
          FN + ": beneficiaryCnpj is over 256 code points");
    }
    String cleaned = SEPARATORS.matcher(Text.trimmed(value)).replaceAll("");
    if (!CNPJ.matcher(cleaned).matches()) {
      throw Http.invalidArgument(
          FN, "beneficiaryCnpj", "transferegov.R1", FN + ": beneficiaryCnpj has an invalid shape");
    }
    return cleaned.toUpperCase(java.util.Locale.ROOT);
  }

  private static long wholeOf(Item row, String name) {
    return row.optWhole(name).orElseThrow(() -> Http.mismatch(FN));
  }

  private static ActionPlan rowOf(Item row) {
    return new ActionPlan(
        wholeOf(row, "id_plano_acao"),
        row.text("codigo_plano_acao"),
        wholeOf(row, "ano_plano_acao"),
        row.text("modalidade_plano_acao"),
        row.text("situacao_plano_acao"),
        row.text("cnpj_beneficiario_plano_acao"),
        row.text("nome_beneficiario_plano_acao"),
        row.text("uf_beneficiario_plano_acao"),
        row.text("nome_parlamentar_emenda_plano_acao"),
        row.text("ano_emenda_parlamentar_plano_acao"),
        row.text("codigo_parlamentar_emenda_plano_acao"),
        wholeOf(row, "sequencial_emenda_parlamentar_plano_acao"),
        row.text("numero_emenda_parlamentar_plano_acao"),
        row.text("codigo_emenda_parlamentar_formatado_plano_acao"),
        row.optText("codigo_descricao_areas_politicas_publicas_plano_acao"),
        row.optText("descricao_programacao_orcamentaria_plano_acao"),
        row.optText("motivo_impedimento_plano_acao"),
        row.decimal("valor_custeio_plano_acao"),
        row.decimal("valor_investimento_plano_acao"),
        wholeOf(row, "id_programa"));
  }
}
