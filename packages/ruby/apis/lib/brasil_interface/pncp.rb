# frozen_string_literal: true

module BrasilInterface
  # PNCP (Portal Nacional de Contratações Públicas) public API client (pncp.R1 to R9).
  #
  # Endpoint discovery referenced github.com/Mcp-Brasil/mcp-brasil (MIT); no code was copied.
  module Pncp
    # Absent and nil optional fields are nil.
    class TenderQuery < Data.define(:start_date, :end_date, :modality, :page)
      def initialize(start_date:, end_date:, modality:, page: nil)
        super
      end
    end

    Tender = Data.define(
      :control_number, :purchase_number, :year, :process, :organ_cnpj, :organ_name,
      :unit_name, :municipality, :uf, :modality_id, :modality_name, :status, :description,
      :estimated_total, :published_at
    )
    TenderPage = Data.define(:items, :has_more)
    Organ = Data.define(
      :cnpj, :legal_name, :trade_name, :legal_nature_code, :legal_nature,
      :sphere, :power, :status, :active, :validated
    )

    BASE_URL = "https://pncp.gov.br"
    PAGE_SIZE = 10
    MODALITY_MAX = 9999
    WHOLE_MAX = 9_007_199_254_740_991
    ISO_DATE = /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/
    CNPJ_DIGITS = /\A[0-9A-Za-z]{12}[0-9]{2}\z/

    module_function

    def list_tenders(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "pncp.listTenders"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      start_d, end_d, modality, page = parse_query(fn, query)
      path = "/api/consulta/v1/contratacoes/publicacao" \
        "?dataInicial=#{start_d}&dataFinal=#{end_d}" \
        "&codigoModalidadeContratacao=#{modality}&pagina=#{page}&tamanhoPagina=#{PAGE_SIZE}"
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "pncp.R7", "#{fn}: HTTP 404") if reply.status == 404
      return TenderPage.new(items: [], has_more: false) if reply.status == 204

      body = Apis::Http.json_of(reply.text, number_key: client.number_key)
      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape") unless body.is_a?(Hash) && body["data"].is_a?(Array)

      items = body["data"].map { |row| tender_of(fn, row, client.number_key) }
      TenderPage.new(items:, has_more: has_more_of(fn, body, client.number_key))
    end

    def get_organ(cnpj, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "pncp.getOrgan"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      digits = cnpj_of(fn, cnpj)
      refusal = Apis::Http::Refusal.new(field: "cnpj", rule: "pncp.R5")
      reply = Apis::Http.get(client, "/api/pncp/v1/orgaos/#{digits}", refusal:)
      return nil if reply.status == 404

      body = Apis::Http.json_of(reply.text)
      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape") unless body.is_a?(Hash)

      item = Apis::Item.new(fn, body)
      Organ.new(
        cnpj: item.text("cnpj"), legal_name: item.text("razaoSocial"),
        trade_name: opt_str(body, item, "nomeFantasia"),
        legal_nature_code: opt_str(body, item, "codigoNaturezaJuridica"),
        legal_nature: opt_str(body, item, "descricaoNaturezaJuridica"),
        sphere: opt_str(body, item, "esferaId"), power: opt_str(body, item, "poderId"),
        status: opt_str(body, item, "situacaoCadastral"),
        active: bool_of(fn, body, "statusAtivo"), validated: bool_of(fn, body, "validado")
      )
    end

    def parse_query(fn, query)
      raise ApiError.bad_argument(fn, "query", "pncp.R2", "query must be a TenderQuery") unless query.is_a?(TenderQuery)

      s_day = parse_date(fn, "startDate", query.start_date)
      e_day = parse_date(fn, "endDate", query.end_date)
      modality = parse_int(fn, "modality", query.modality, MODALITY_MAX)
      page = query.page.nil? ? 1 : parse_int(fn, "page", query.page, WHOLE_MAX)
      raise ApiError.bad_argument(fn, "endDate", "pncp.R2", "endDate must be >= startDate") if s_day > e_day

      [Apis::IsoDate.iso_date(s_day).delete("-"), Apis::IsoDate.iso_date(e_day).delete("-"), modality, page]
    end

    def parse_date(fn, field, value)
      raise ApiError.bad_argument(fn, field, "pncp.R2", "#{field} must be a string") unless value.is_a?(String)
      raise ApiError.new(:invalid_input, fn, "pncp.R2", "#{field} is not an ISO date", field:) unless ISO_DATE.match?(value)

      Apis::IsoDate.parse_day(value) ||
        raise(ApiError.new(:invalid_input, fn, "pncp.R2", "#{field} is not an ISO date", field:))
    end

    def parse_int(fn, field, value, max)
      ok = value.is_a?(Integer) && value >= 1 && value <= max
      raise ApiError.bad_argument(fn, field, "pncp.R2", "#{field} must be in [1, #{max}]") unless ok

      value
    end

    def cnpj_of(fn, value)
      raise ApiError.bad_argument(fn, "cnpj", "pncp.R5", "cnpj is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.new(:invalid_input, fn, "pncp.R5", "#{fn}: invalid text", field: "cnpj") if Apis::Http.text(value).nil?

      digits = Apis::Text.trimmed(value).delete("./ -")
      return digits.upcase if CNPJ_DIGITS.match?(digits)

      raise ApiError.bad_argument(fn, "cnpj", "pncp.R5", "cnpj must be 12 alphanumeric characters and 2 digits")
    end

    def tender_of(fn, row, number_key)
      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape") unless row.is_a?(Hash)

      item = Apis::Item.new(fn, row, number_key)
      organ = item.item("orgaoEntidade")
      unit = item.item("unidadeOrgao")
      est = (!row.key?("valorTotalEstimado") || row["valorTotalEstimado"].nil?) ? nil : item.decimal("valorTotalEstimado")
      Tender.new(
        control_number: item.text("numeroControlePNCP"), purchase_number: item.text("numeroCompra"),
        year: whole_of(fn, row["anoCompra"], number_key), process: opt_str(row, item, "processo"),
        organ_cnpj: organ.text("cnpj"), organ_name: organ.text("razaoSocial"),
        unit_name: unit.text("nomeUnidade"), municipality: unit.text("municipioNome"), uf: unit.text("ufSigla"),
        modality_id: whole_of(fn, row["modalidadeId"], number_key), modality_name: item.text("modalidadeNome"),
        status: item.text("situacaoCompraNome"), description: item.text("objetoCompra"),
        estimated_total: est, published_at: item.text("dataPublicacaoPncp")
      )
    end

    def has_more_of(fn, body, number_key)
      if body.key?("paginasRestantes") && !body["paginasRestantes"].nil?
        return whole_of(fn, body["paginasRestantes"], number_key).positive?
      end
      if body.key?("numeroPagina") && body.key?("totalPaginas")
        return whole_of(fn, body["numeroPagina"], number_key) < whole_of(fn, body["totalPaginas"], number_key)
      end

      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape")
    end

    def whole_of(fn, value, number_key)
      bad = !(value.is_a?(Hash) && value.length == 1 && value[number_key].is_a?(String))
      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape") if bad

      text = value[number_key]
      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape") unless /\A[0-9]+\z/.match?(text)

      num = Integer(text, 10)
      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape") if num > WHOLE_MAX

      num
    end

    def opt_str(row, item, key)
      (!row.key?(key) || row[key].nil?) ? nil : item.text(key)
    end

    def bool_of(fn, row, key)
      val = row[key]
      return val if val.is_a?(TrueClass) || val.is_a?(FalseClass)

      raise ApiError.new(:upstream, fn, "C-ERR-2", "#{fn}: bad shape")
    end

    private_class_method :parse_query, :parse_date, :parse_int, :cnpj_of,
      :tender_of, :has_more_of, :whole_of, :opt_str, :bool_of
    private_constant :BASE_URL, :PAGE_SIZE, :MODALITY_MAX, :WHOLE_MAX, :ISO_DATE, :CNPJ_DIGITS
  end
end
