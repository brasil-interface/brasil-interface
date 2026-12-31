# frozen_string_literal: true

module BrasilInterface
  # TransfereGov special transfer action plans without bank data (transferegov.R1 to R8).
  module Transferegov
    # Absent and nil optional fields are nil.
    class ActionPlanQuery < Data.define(:year, :beneficiary_cnpj, :page)
      def initialize(year: nil, beneficiary_cnpj: nil, page: nil)
        super
      end
    end

    ActionPlan = Data.define(
      :id, :code, :year, :modality, :status,
      :beneficiary_cnpj, :beneficiary_name, :beneficiary_uf,
      :parliamentarian_name, :amendment_year, :parliamentarian_code,
      :amendment_sequence, :amendment_number, :amendment_formatted_code,
      :policy_areas, :budget_description, :impediment_reason,
      :current_expense_amount, :investment_amount, :program_id
    )
    ActionPlanPage = Data.define(:items, :has_more)

    BASE_URL = "https://api.transferegov.gestao.gov.br"
    PATH = "/transferenciasespeciais/plano_acao_especial"
    PAGE_SIZE = 100
    YEAR_MIN = 2020
    YEAR_MAX = 9999
    PAGE_MAX = 1_000_000
    COUNT_MAX = 9_007_199_254_740_991
    SELECT = %w[
      id_plano_acao codigo_plano_acao ano_plano_acao modalidade_plano_acao
      situacao_plano_acao cnpj_beneficiario_plano_acao nome_beneficiario_plano_acao
      uf_beneficiario_plano_acao nome_parlamentar_emenda_plano_acao
      ano_emenda_parlamentar_plano_acao codigo_parlamentar_emenda_plano_acao
      sequencial_emenda_parlamentar_plano_acao numero_emenda_parlamentar_plano_acao
      codigo_emenda_parlamentar_formatado_plano_acao
      codigo_descricao_areas_politicas_publicas_plano_acao
      descricao_programacao_orcamentaria_plano_acao motivo_impedimento_plano_acao
      valor_custeio_plano_acao valor_investimento_plano_acao id_programa
    ].join(",").freeze
    FIELDS = %w[
      id_plano_acao codigo_plano_acao ano_plano_acao modalidade_plano_acao
      situacao_plano_acao cnpj_beneficiario_plano_acao nome_beneficiario_plano_acao
      uf_beneficiario_plano_acao nome_parlamentar_emenda_plano_acao
      ano_emenda_parlamentar_plano_acao codigo_parlamentar_emenda_plano_acao
      sequencial_emenda_parlamentar_plano_acao numero_emenda_parlamentar_plano_acao
      codigo_emenda_parlamentar_formatado_plano_acao
      codigo_descricao_areas_politicas_publicas_plano_acao
      descricao_programacao_orcamentaria_plano_acao motivo_impedimento_plano_acao
      valor_custeio_plano_acao valor_investimento_plano_acao id_programa
    ].freeze

    module_function

    def list_action_plans(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "transferegov.listActionPlans"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      year, cnpj, page = check_query(fn, query)
      params = ["select=#{SELECT}"]
      params << "ano_plano_acao=eq.#{year}" unless year.nil?
      params << "cnpj_beneficiario_plano_acao=eq.#{cnpj}" unless cnpj.nil?
      params << "order=id_plano_acao.asc"
      params << "limit=#{PAGE_SIZE + 1}"
      params << "offset=#{(page - 1) * PAGE_SIZE}"
      reply = Apis::Http.get(client, "#{PATH}?#{params.join("&")}")
      raise ApiError.new(:not_found, fn, "transferegov.R6", "#{fn}: HTTP 404") if reply.status == 404

      body = Apis::Http.json_of(reply.text, number_key: client.number_key)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Array)

      rows = body.map { |raw| row_of(fn, raw, client.number_key) }
      has_more = rows.length > PAGE_SIZE
      ActionPlanPage.new(items: has_more ? rows.first(PAGE_SIZE) : rows, has_more:)
    end

    def check_query(fn, query)
      raise ApiError.bad_argument(fn, "query", "transferegov.R1", "query must be an ActionPlanQuery") unless query.is_a?(ActionPlanQuery)

      year = query.year.nil? ? nil : whole_in(fn, "year", query.year, YEAR_MIN, YEAR_MAX)
      cnpj = query.beneficiary_cnpj.nil? ? nil : normalize_cnpj(fn, query.beneficiary_cnpj)
      page = query.page.nil? ? 1 : whole_in(fn, "page", query.page, 1, PAGE_MAX)
      [year, cnpj, page]
    end

    def whole_in(fn, field, value, min, max)
      number = if value.is_a?(Integer)
        value
      elsif value.is_a?(Float) && value.finite? && value == value.truncate
        value.to_i
      else
        raise ApiError.bad_argument(fn, field, "transferegov.R1", "#{field} must be an integer")
      end
      raise ApiError.bad_argument(fn, field, "transferegov.R1", "#{field} must be between #{min} and #{max}") if number < min || number > max

      number
    end

    def normalize_cnpj(fn, value)
      raise ApiError.bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", "beneficiaryCnpj is not valid text") if Apis::Http.text(value).nil?
      raise ApiError.bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", "beneficiaryCnpj is over 256 code points") unless Apis::Text.within_cap?(value)

      cleaned = Apis::Text.trimmed(value).gsub(%r{[./\- ]}, "")
      unless cleaned.match?(/\A[0-9A-Za-z]{12}[0-9]{2}\z/)
        raise ApiError.bad_argument(fn, "beneficiaryCnpj", "transferegov.R1", "beneficiaryCnpj must be 14 alphanumeric characters ending in 2 digits")
      end

      cleaned.upcase(:ascii)
    end

    def row_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      ActionPlan.new(
        id: count_of(fn, row, "id_plano_acao"),
        code: row.text("codigo_plano_acao"),
        year: count_of(fn, row, "ano_plano_acao"),
        modality: row.text("modalidade_plano_acao"),
        status: row.text("situacao_plano_acao"),
        beneficiary_cnpj: row.text("cnpj_beneficiario_plano_acao"),
        beneficiary_name: row.text("nome_beneficiario_plano_acao"),
        beneficiary_uf: row.text("uf_beneficiario_plano_acao"),
        parliamentarian_name: row.text("nome_parlamentar_emenda_plano_acao"),
        amendment_year: row.text("ano_emenda_parlamentar_plano_acao"),
        parliamentarian_code: row.text("codigo_parlamentar_emenda_plano_acao"),
        amendment_sequence: count_of(fn, row, "sequencial_emenda_parlamentar_plano_acao"),
        amendment_number: row.text("numero_emenda_parlamentar_plano_acao"),
        amendment_formatted_code: row.text("codigo_emenda_parlamentar_formatado_plano_acao"),
        policy_areas: row.opt_text("codigo_descricao_areas_politicas_publicas_plano_acao"),
        budget_description: row.opt_text("descricao_programacao_orcamentaria_plano_acao"),
        impediment_reason: row.opt_text("motivo_impedimento_plano_acao"),
        current_expense_amount: row.decimal("valor_custeio_plano_acao"),
        investment_amount: row.decimal("valor_investimento_plano_acao"),
        program_id: count_of(fn, row, "id_programa")
      )
    end

    def count_of(fn, row, name)
      text = row.decimal(name)
      raise Apis::Http.mismatch(fn) unless text.match?(/\A[0-9]+\z/) && text.to_i <= COUNT_MAX

      text.to_i
    end

    private_class_method :check_query, :whole_in, :normalize_cnpj, :row_of, :count_of
    private_constant :BASE_URL, :PATH, :PAGE_SIZE, :YEAR_MIN, :YEAR_MAX, :PAGE_MAX, :COUNT_MAX, :SELECT, :FIELDS
  end
end
