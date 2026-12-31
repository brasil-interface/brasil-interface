# frozen_string_literal: true

module BrasilInterface
  # TCU Open Data: public rulings and debarred legal entities (tcu.R1 to R9).
  module Tcu
    Ruling = Data.define(:key, :type, :year, :title, :number, :minutes_number, :panel,
      :session_date, :rapporteur, :status, :summary, :file, :pdf, :link)

    DebarredCompany = Data.define(:case_number, :name, :cnpj, :municipality, :state,
      :ruling_number, :ruling_date, :final_judgment_date, :sanction_end_date,
      :deliberations, :tracking)

    RULINGS_BASE = "https://dados-abertos.apps.tcu.gov.br"
    RULINGS_PATH = "/api/acordao/recupera-acordaos"
    DEBARRED_BASE = "https://certidoes.apps.tcu.gov.br"
    DEBARRED_PATH = "/api/publico/responsaveis-inidoneos"
    MAX_OFFSET = 9_007_199_254_740_991
    MAX_LIMIT = 100
    BR_DATE = %r{\A([0-9]{2})/([0-9]{2})/([0-9]{4})\z}
    RULING_FIELDS = %w[key tipo anoAcordao titulo numeroAcordao numeroAta colegiado dataSessao relator situacao sumario urlArquivo urlArquivoPdf urlAcordao].freeze
    DEBARRED_FIELDS = %w[tipoRegistro numeroProcessoFormatado nome numeroRegistro municipio uf numeroAcordaoFormatado dataAcordao dataTransitoEmJulgado dataFinalSancao linkDeliberacoesProcesso linkAcompanhamentoProcesso].freeze

    module_function

    # List public TCU rulings with offset and limit pagination (tcu.R1 to R5, R9).
    def list_rulings(offset, limit, base_url: RULINGS_BASE, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "tcu.listRulings"
      client = Apis::Http.client(fn, RULINGS_BASE, base_url:, timeout:, user_agent:)
      start = check_int(fn, "offset", "tcu.R1", offset, 0, MAX_OFFSET)
      count = check_int(fn, "limit", "tcu.R2", limit, 1, MAX_LIMIT)
      reply = Apis::Http.get(client, "#{RULINGS_PATH}?inicio=#{start}&quantidade=#{count}")
      raise ApiError.new(:not_found, fn, "tcu.R5", "#{fn}: HTTP 404") if reply.status == 404

      Apis::Item.array_of(fn, Apis::Http.json_of(reply.text)).map { |raw| ruling_of(fn, raw) }
    end

    # List debarred legal entities (CNPJ) sanctioned by TCU via POST (tcu.R6 to R8).
    def list_debarred_companies(base_url: DEBARRED_BASE, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "tcu.listDebarredCompanies"
      client = Apis::Http.client(fn, DEBARRED_BASE, base_url:, timeout:, user_agent:)
      reply = Apis::Http.post(client, DEBARRED_PATH, "{}")
      raise ApiError.new(:not_found, fn, "tcu.R8", "#{fn}: HTTP 404") if reply.status == 404

      Apis::Item.array_of(fn, Apis::Http.json_of(reply.text)).filter_map { |raw| debarred_of(fn, raw) }
    end

    def check_int(fn, field, rule, value, min, max)
      raise ApiError.new(:invalid_input, fn, rule, "#{fn}: #{field} must be an integer", field:) unless value.is_a?(Integer)
      raise ApiError.bad_argument(fn, field, rule, "#{field} must be between #{min} and #{max}") if value < min || value > max

      value
    end

    def br_date(fn, row, name)
      match = BR_DATE.match(row.text(name))
      raise Apis::Http.mismatch(fn) if match.nil?

      iso = "#{match[3]}-#{match[2]}-#{match[1]}"
      raise Apis::Http.mismatch(fn) if Apis::IsoDate.parse_day(iso).nil?

      iso
    end

    def ruling_of(fn, raw)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && RULING_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw)
      Ruling.new(
        key: row.text("key"),
        type: row.text("tipo"),
        year: row.text("anoAcordao"),
        title: row.text("titulo"),
        number: row.text("numeroAcordao"),
        minutes_number: row.opt_text("numeroAta"),
        panel: row.text("colegiado"),
        session_date: br_date(fn, row, "dataSessao"),
        rapporteur: row.text("relator"),
        status: row.text("situacao"),
        summary: row.opt_text("sumario"),
        file: row.opt_text("urlArquivo"),
        pdf: row.opt_text("urlArquivoPdf"),
        link: row.opt_text("urlAcordao")
      )
    end

    def debarred_of(fn, raw)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && raw.key?("tipoRegistro")

      row = Apis::Item.new(fn, raw)
      return nil unless row.text("tipoRegistro") == "CNPJ"
      raise Apis::Http.mismatch(fn) unless DEBARRED_FIELDS.all? { |name| raw.key?(name) }

      DebarredCompany.new(
        case_number: row.text("numeroProcessoFormatado"),
        name: row.text("nome"),
        cnpj: row.opt_text("numeroRegistro"),
        municipality: row.opt_text("municipio"),
        state: row.opt_text("uf"),
        ruling_number: row.text("numeroAcordaoFormatado"),
        ruling_date: br_date(fn, row, "dataAcordao"),
        final_judgment_date: br_date(fn, row, "dataTransitoEmJulgado"),
        sanction_end_date: br_date(fn, row, "dataFinalSancao"),
        deliberations: row.text("linkDeliberacoesProcesso"),
        tracking: row.text("linkAcompanhamentoProcesso")
      )
    end

    private_class_method :check_int, :br_date, :ruling_of, :debarred_of
    private_constant :RULINGS_BASE, :RULINGS_PATH, :DEBARRED_BASE, :DEBARRED_PATH, :MAX_OFFSET, :MAX_LIMIT, :BR_DATE, :RULING_FIELDS, :DEBARRED_FIELDS
  end
end
