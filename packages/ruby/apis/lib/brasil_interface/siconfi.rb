# frozen_string_literal: true

module BrasilInterface
  # Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10).
  module Siconfi
    # Absent and nil optional fields are nil.
    class RreoQuery < Data.define(:year, :period, :entity_code, :statement_type, :annex)
      def initialize(year:, period:, entity_code:, statement_type: nil, annex: nil)
        super
      end
    end

    # Absent and nil optional fields are nil.
    class RgfQuery < Data.define(:year, :period, :entity_code, :power, :periodicity, :statement_type, :annex)
      def initialize(year:, period:, entity_code:, power:, periodicity: nil, statement_type: nil, annex: nil)
        super
      end
    end

    # Absent and nil optional fields are nil.
    class DcaQuery < Data.define(:year, :entity_code, :annex)
      def initialize(year:, entity_code:, annex: nil)
        super
      end
    end

    SiconfiEntity = Data.define(:ibge_code, :name, :is_capital, :region, :uf, :sphere, :year, :population, :cnpj)
    RreoEntry = Data.define(:year, :statement_type, :period, :periodicity, :institution, :ibge_code, :uf,
      :population, :annex, :sphere, :label, :column, :account_code, :account, :value)
    RgfEntry = Data.define(:year, :period, :periodicity, :institution, :ibge_code, :uf, :power,
      :population, :annex, :sphere, :label, :column, :account_code, :account, :value)
    DcaEntry = Data.define(:year, :institution, :ibge_code, :uf, :annex, :label, :column, :account_code,
      :account, :value, :population)

    BASE_URL = "https://apidatalake.tesouro.gov.br"
    PREFIX = "/ords/siconfi/tt"
    MAX_PAGES = 20
    COUNT_MAX = 9_007_199_254_740_991
    YEAR_MIN = 1
    YEAR_MAX = 9999
    ENTITY_MIN = 1
    ENTITY_MAX = 9_999_999
    POWERS = %w[E L J M D].freeze
    RREO_STATEMENTS = {standard: "RREO", simplified: "RREO Simplificado"}.freeze
    RGF_STATEMENTS = {standard: "RGF", simplified: "RGF Simplificado"}.freeze
    PERIODICITIES = {quadrimestral: "Q", semestral: "S"}.freeze

    ENTITY_FIELDS = %w[cod_ibge ente capital regiao uf esfera exercicio populacao cnpj].freeze
    RREO_FIELDS = %w[exercicio demonstrativo periodo periodicidade instituicao cod_ibge uf populacao anexo esfera rotulo coluna cod_conta conta valor].freeze
    RGF_FIELDS = %w[exercicio periodo periodicidade instituicao cod_ibge uf co_poder populacao anexo esfera rotulo coluna cod_conta conta valor].freeze
    DCA_FIELDS = %w[exercicio instituicao cod_ibge uf anexo rotulo coluna cod_conta conta valor populacao].freeze

    module_function

    def list_entities(base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "siconfi.listEntities"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      fetch_all(fn, client, "#{PREFIX}/entes").map { |raw| entity_of(fn, raw, client.number_key) }
    end

    def get_rreo(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "siconfi.getRreo"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      raise ApiError.bad_argument(fn, "query", "siconfi.R4", "query must be a RreoQuery") unless query.is_a?(RreoQuery)

      y = whole_arg(fn, "year", "siconfi.R4", query.year, YEAR_MIN, YEAR_MAX)
      p = whole_arg(fn, "period", "siconfi.R4", query.period, 1, 6)
      e = whole_arg(fn, "entityCode", "siconfi.R4", query.entity_code, ENTITY_MIN, ENTITY_MAX)
      stmt = choice_opt(fn, "statementType", "siconfi.R4", query.statement_type || :standard, RREO_STATEMENTS)
      clean_annex = annex_opt(fn, query.annex)
      path = "#{PREFIX}/rreo?an_exercicio=#{y}&nr_periodo=#{p}&co_tipo_demonstrativo=#{encode_value(stmt)}&id_ente=#{e}"
      path += "&no_anexo=#{encode_value(clean_annex)}" unless clean_annex.nil?
      fetch_all(fn, client, path).map { |raw| rreo_of(fn, raw, client.number_key) }
    end

    def get_rgf(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "siconfi.getRgf"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      raise ApiError.bad_argument(fn, "query", "siconfi.R5", "query must be a RgfQuery") unless query.is_a?(RgfQuery)

      per = choice_opt(fn, "periodicity", "siconfi.R5", query.periodicity || :quadrimestral, PERIODICITIES)
      y = whole_arg(fn, "year", "siconfi.R5", query.year, YEAR_MIN, YEAR_MAX)
      p_max = (per == "Q") ? 3 : 2
      p = whole_arg(fn, "period", "siconfi.R5", query.period, 1, p_max)
      e = whole_arg(fn, "entityCode", "siconfi.R5", query.entity_code, ENTITY_MIN, ENTITY_MAX)
      pw = power_arg(fn, query.power)
      stmt = choice_opt(fn, "statementType", "siconfi.R5", query.statement_type || :standard, RGF_STATEMENTS)
      clean_annex = annex_opt(fn, query.annex)
      path = "#{PREFIX}/rgf?an_exercicio=#{y}&in_periodicidade=#{per}&nr_periodo=#{p}" \
             "&co_tipo_demonstrativo=#{encode_value(stmt)}&co_poder=#{pw}&id_ente=#{e}"
      path += "&no_anexo=#{encode_value(clean_annex)}" unless clean_annex.nil?
      fetch_all(fn, client, path).map { |raw| rgf_of(fn, raw, client.number_key) }
    end

    def get_dca(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "siconfi.getDca"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      raise ApiError.bad_argument(fn, "query", "siconfi.R6", "query must be a DcaQuery") unless query.is_a?(DcaQuery)

      y = whole_arg(fn, "year", "siconfi.R6", query.year, YEAR_MIN, YEAR_MAX)
      e = whole_arg(fn, "entityCode", "siconfi.R6", query.entity_code, ENTITY_MIN, ENTITY_MAX)
      clean_annex = annex_opt(fn, query.annex)
      path = "#{PREFIX}/dca?an_exercicio=#{y}&id_ente=#{e}"
      path += "&no_anexo=#{encode_value(clean_annex)}" unless clean_annex.nil?
      fetch_all(fn, client, path).map { |raw| dca_of(fn, raw, client.number_key) }
    end

    def encode_value(text)
      text.b.gsub(/[^A-Za-z0-9_.~-]/) { |byte| format("%%%02X", byte.ord) }
    end

    def whole_arg(fn, field, rule, value, lo, hi)
      raise ApiError.new(:invalid_input, fn, rule, "#{fn}: #{field} must be an integer", field:) unless value.is_a?(Integer)
      raise ApiError.bad_argument(fn, field, rule, "#{field} must be between #{lo} and #{hi}") if value < lo || value > hi

      value
    end

    def power_arg(fn, value)
      raise ApiError.bad_argument(fn, "power", "siconfi.R5", "power is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.new(:invalid_input, fn, "siconfi.R5", "#{fn}: power is not valid text", field: "power") if Apis::Http.text(value).nil?

      text = Apis::Text.trimmed(value).upcase(:ascii)
      raise ApiError.bad_argument(fn, "power", "siconfi.R5", "power must be E, L, J, M or D") unless POWERS.include?(text)

      text
    end

    def annex_opt(fn, value)
      return nil if value.nil?

      raise ApiError.bad_argument(fn, "annex", "siconfi.R7", "annex is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.bad_argument(fn, "annex", "siconfi.R7", "annex must be valid text") if Apis::Http.text(value).nil?

      text = Apis::Text.trimmed(value)
      raise ApiError.bad_argument(fn, "annex", "siconfi.R7", "annex is empty") if text.empty?

      text
    end

    def choice_opt(fn, field, rule, value, allowed)
      sym = value.is_a?(String) ? value.to_sym : value
      mapped = allowed[sym]
      raise ApiError.bad_argument(fn, field, rule, "invalid #{field}") if mapped.nil?

      mapped
    end

    def fetch_all(fn, client, path)
      out = [] #: Array[untyped]
      offset = 0
      sep = path.include?("?") ? "&" : "?"
      MAX_PAGES.times do
        page_path = offset.zero? ? path : "#{path}#{sep}offset=#{offset}"
        reply = Apis::Http.get(client, page_path)
        raise ApiError.new(:not_found, fn, "siconfi.R9", "#{fn}: HTTP 404") if reply.status == 404

        body = Apis::Http.json_of(reply.text, number_key: client.number_key)
        unless body.is_a?(Hash) && body.key?("items") && body.key?("hasMore")
          raise ApiError.new(:upstream, fn, "siconfi.R2", "#{fn}: reply missing items or hasMore")
        end

        has_more = body["hasMore"]
        unless has_more == true || has_more == false
          raise ApiError.new(:upstream, fn, "siconfi.R2", "#{fn}: hasMore must be a boolean")
        end

        items = Apis::Item.array_of(fn, body["items"])
        raise ApiError.new(:upstream, fn, "siconfi.R2", "#{fn}: empty page with hasMore=true") if has_more && items.empty?

        out.concat(items)
        return out unless has_more

        offset += items.length
      end
      raise ApiError.new(:upstream, fn, "siconfi.R2", "#{fn}: too many pages")
    end

    def count_of(fn, row, name)
      text = row.decimal(name)
      raise Apis::Http.mismatch(fn) unless text.match?(/\A[0-9]+\z/) && text.to_i <= COUNT_MAX

      text.to_i
    end

    def capital_of(fn, value)
      text = Apis::Text.trimmed(value)
      return true if text == "1"
      return false if text == "0"

      raise ApiError.new(:upstream, fn, "siconfi.R3", "#{fn}: invalid capital flag")
    end

    def entity_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && ENTITY_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      SiconfiEntity.new(ibge_code: count_of(fn, row, "cod_ibge"), name: row.text("ente"),
        is_capital: capital_of(fn, row.text("capital")), region: row.text("regiao"), uf: row.opt_text("uf"),
        sphere: row.text("esfera"), year: count_of(fn, row, "exercicio"), population: count_of(fn, row, "populacao"),
        cnpj: row.text("cnpj"))
    end

    def rreo_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && RREO_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      RreoEntry.new(year: count_of(fn, row, "exercicio"), statement_type: row.text("demonstrativo"),
        period: count_of(fn, row, "periodo"), periodicity: row.text("periodicidade"),
        institution: row.text("instituicao"), ibge_code: count_of(fn, row, "cod_ibge"), uf: row.text("uf"),
        population: count_of(fn, row, "populacao"), annex: row.text("anexo"), sphere: row.text("esfera"),
        label: row.text("rotulo"), column: row.text("coluna"), account_code: row.text("cod_conta"),
        account: row.text("conta"), value: row.decimal("valor"))
    end

    def rgf_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && RGF_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      RgfEntry.new(year: count_of(fn, row, "exercicio"), period: count_of(fn, row, "periodo"),
        periodicity: row.text("periodicidade"), institution: row.text("instituicao"),
        ibge_code: count_of(fn, row, "cod_ibge"), uf: row.text("uf"), power: row.text("co_poder"),
        population: count_of(fn, row, "populacao"), annex: row.text("anexo"), sphere: row.text("esfera"),
        label: row.text("rotulo"), column: row.text("coluna"), account_code: row.text("cod_conta"),
        account: row.text("conta"), value: row.decimal("valor"))
    end

    def dca_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && DCA_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      DcaEntry.new(year: count_of(fn, row, "exercicio"), institution: row.text("instituicao"),
        ibge_code: count_of(fn, row, "cod_ibge"), uf: row.text("uf"), annex: row.text("anexo"),
        label: row.text("rotulo"), column: row.text("coluna"), account_code: row.text("cod_conta"),
        account: row.text("conta"), value: row.decimal("valor"), population: count_of(fn, row, "populacao"))
    end

    private_class_method :encode_value, :whole_arg, :power_arg, :annex_opt, :choice_opt, :fetch_all,
      :count_of, :capital_of, :entity_of, :rreo_of, :rgf_of, :dca_of
    private_constant :BASE_URL, :PREFIX, :MAX_PAGES, :COUNT_MAX, :YEAR_MIN, :YEAR_MAX, :ENTITY_MIN, :ENTITY_MAX,
      :POWERS, :RREO_STATEMENTS, :RGF_STATEMENTS, :PERIODICITIES, :ENTITY_FIELDS, :RREO_FIELDS, :RGF_FIELDS, :DCA_FIELDS
  end
end
