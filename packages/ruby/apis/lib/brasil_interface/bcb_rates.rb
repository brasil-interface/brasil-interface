# frozen_string_literal: true

module BrasilInterface
  # Banco Central Olinda taxaJuros v2 interest rates (bcbRates.R1 to R11).
  # Historical weighted-average effective rates per institution, not a credit offer.
  module BcbRates
    # Absent and nil optional fields are nil.
    class HomeLoanRatesQuery < Data.define(:year_month, :modality, :page)
      def initialize(year_month:, modality: nil, page: nil)
        super
      end
    end

    HomeLoanRate = Data.define(:year_month, :month_label, :modality, :position, :institution, :cnpj8, :rate_per_month, :rate_per_year)
    HomeLoanRatePage = Data.define(:items, :has_more)
    # Absent and nil optional fields are nil.
    class DailyRatesQuery < Data.define(:start_date, :segment, :modality, :page)
      def initialize(start_date:, segment: nil, modality: nil, page: nil)
        super
      end
    end

    DailyRate = Data.define(:start_date, :end_date, :segment, :modality, :position, :institution, :cnpj8, :rate_per_month, :rate_per_year)
    DailyRatePage = Data.define(:items, :has_more)
    DailyPeriod = Data.define(:start_date, :end_date)

    BASE_URL = "https://olinda.bcb.gov.br"
    HOME_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes"
    DAILY_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo"
    PERIODS_PATH = "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas"
    PAGE_SIZE = 100
    MAX_PAGE = 10_000_000
    COUNT_MAX = 9_007_199_254_740_991
    YEAR_MONTH_RE = /\A[0-9]{4}-(0[1-9]|1[0-2])\z/
    HOME_FIELDS = %w[anoMes Mes Modalidade Posicao InstituicaoFinanceira cnpj8 TaxaJurosAoMes TaxaJurosAoAno].freeze
    DAILY_FIELDS = %w[InicioPeriodo FimPeriodo Segmento Modalidade Posicao InstituicaoFinanceira cnpj8 TaxaJurosAoMes TaxaJurosAoAno].freeze
    PERIOD_FIELDS = %w[inicioPeriodo fimPeriodo].freeze
    FN_HOME = "bcbRates.listHomeLoanRates"
    FN_DAILY = "bcbRates.listDailyRates"
    FN_PERIODS = "bcbRates.listDailyPeriods"

    module_function

    def list_home_loan_rates(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      client = Apis::Http.client(FN_HOME, BASE_URL, base_url:, timeout:, user_agent:)
      year_month, modality, page = parse_home_query(query)
      filter = "anoMes%20eq%20%27#{odata_literal(year_month)}%27"
      filter = "#{filter}%20and%20Modalidade%20eq%20%27#{odata_literal(modality)}%27" unless modality.nil?
      rows = fetch_values(client, FN_HOME, "#{HOME_PATH}?$filter=#{filter}&$top=#{PAGE_SIZE + 1}&$skip=#{(page - 1) * PAGE_SIZE}&$format=json")
        .map { |raw| home_rate_of(raw, client.number_key) }
      has_more = rows.length > PAGE_SIZE
      HomeLoanRatePage.new(items: has_more ? rows.first(PAGE_SIZE) : rows, has_more:)
    end

    def list_daily_rates(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      client = Apis::Http.client(FN_DAILY, BASE_URL, base_url:, timeout:, user_agent:)
      start_date, segment, modality, page = parse_daily_query(query)
      filter = "InicioPeriodo%20eq%20%27#{odata_literal(start_date)}%27"
      filter = "#{filter}%20and%20Segmento%20eq%20%27#{odata_literal(segment)}%27" unless segment.nil?
      filter = "#{filter}%20and%20Modalidade%20eq%20%27#{odata_literal(modality)}%27" unless modality.nil?
      rows = fetch_values(client, FN_DAILY, "#{DAILY_PATH}?$filter=#{filter}&$top=#{PAGE_SIZE + 1}&$skip=#{(page - 1) * PAGE_SIZE}&$format=json")
        .map { |raw| daily_rate_of(raw, client.number_key) }
      has_more = rows.length > PAGE_SIZE
      DailyRatePage.new(items: has_more ? rows.first(PAGE_SIZE) : rows, has_more:)
    end

    def list_daily_periods(base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      client = Apis::Http.client(FN_PERIODS, BASE_URL, base_url:, timeout:, user_agent:)
      path = "#{PERIODS_PATH}?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json"
      fetch_values(client, FN_PERIODS, path).map do |raw|
        raise Apis::Http.mismatch(FN_PERIODS) unless raw.is_a?(Hash) && PERIOD_FIELDS.all? { |name| raw.key?(name) }

        row = Apis::Item.new(FN_PERIODS, raw, client.number_key)
        DailyPeriod.new(start_date: row.text("inicioPeriodo"), end_date: row.text("fimPeriodo"))
      end
    end

    def fetch_values(client, fn, path)
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "bcbRates.R6", "#{fn}: HTTP 404") if reply.status == 404

      body = Apis::Http.json_of(reply.text, number_key: client.number_key)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Hash)

      Apis::Item.array_of(fn, body["value"])
    end

    def parse_home_query(query)
      raise ApiError.bad_argument(FN_HOME, "query", "bcbRates.R1", "query must be a HomeLoanRatesQuery") unless query.is_a?(HomeLoanRatesQuery)

      year_month = check_text(FN_HOME, "yearMonth", "bcbRates.R1", query.year_month)
      raise ApiError.bad_argument(FN_HOME, "yearMonth", "bcbRates.R1", "yearMonth must match YYYY-MM") unless year_month.match?(YEAR_MONTH_RE)

      modality = query.modality.nil? ? nil : check_text(FN_HOME, "modality", "bcbRates.R2", query.modality)
      [year_month, modality, check_page(FN_HOME, query.page)]
    end

    def parse_daily_query(query)
      raise ApiError.bad_argument(FN_DAILY, "query", "bcbRates.R1", "query must be a DailyRatesQuery") unless query.is_a?(DailyRatesQuery)

      start_date = check_text(FN_DAILY, "startDate", "bcbRates.R9", query.start_date)
      raise ApiError.bad_argument(FN_DAILY, "startDate", "bcbRates.R9", "startDate must be a real YYYY-MM-DD") if Apis::IsoDate.parse_day(start_date).nil?

      segment = query.segment.nil? ? nil : check_text(FN_DAILY, "segment", "bcbRates.R9", query.segment)
      modality = query.modality.nil? ? nil : check_text(FN_DAILY, "modality", "bcbRates.R2", query.modality)
      [start_date, segment, modality, check_page(FN_DAILY, query.page)]
    end

    def check_page(fn, raw)
      page = raw.nil? ? 1 : raw
      unless page.is_a?(Integer) && page >= 1 && page <= MAX_PAGE
        raise ApiError.bad_argument(fn, "page", "bcbRates.R3", "page must be between 1 and #{MAX_PAGE}")
      end

      page
    end

    def check_text(fn, field, rule, value)
      raise ApiError.bad_argument(fn, field, rule, "#{field} is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.new(:invalid_input, fn, rule, "#{fn}: #{field} is not valid text", field:) if Apis::Http.text(value).nil?

      text = Apis::Text.trimmed(value)
      raise ApiError.bad_argument(fn, field, rule, "#{field} is empty") if text.empty?

      text
    end

    def odata_literal(value)
      value.gsub("'", "''").b.gsub(/[^A-Za-z0-9_.~-]/) { |byte| format("%%%02X", byte.ord) }
    end

    def whole_of(fn, row, key)
      text = row.decimal(key)
      raise Apis::Http.mismatch(fn) unless text.match?(/\A[0-9]+\z/) && text.to_i <= COUNT_MAX

      text.to_i
    end

    def home_rate_of(raw, number_key)
      raise Apis::Http.mismatch(FN_HOME) unless raw.is_a?(Hash) && HOME_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(FN_HOME, raw, number_key)
      HomeLoanRate.new(year_month: row.text("anoMes"), month_label: row.text("Mes"), modality: row.text("Modalidade"),
        position: whole_of(FN_HOME, row, "Posicao"), institution: row.text("InstituicaoFinanceira"), cnpj8: row.text("cnpj8"),
        rate_per_month: row.decimal("TaxaJurosAoMes"), rate_per_year: row.decimal("TaxaJurosAoAno"))
    end

    def daily_rate_of(raw, number_key)
      raise Apis::Http.mismatch(FN_DAILY) unless raw.is_a?(Hash) && DAILY_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(FN_DAILY, raw, number_key)
      DailyRate.new(start_date: row.text("InicioPeriodo"), end_date: row.text("FimPeriodo"), segment: row.text("Segmento"),
        modality: row.text("Modalidade"), position: whole_of(FN_DAILY, row, "Posicao"),
        institution: row.text("InstituicaoFinanceira"), cnpj8: row.text("cnpj8"),
        rate_per_month: row.decimal("TaxaJurosAoMes"), rate_per_year: row.decimal("TaxaJurosAoAno"))
    end

    private_class_method :fetch_values, :parse_home_query, :parse_daily_query, :check_page,
      :check_text, :odata_literal, :whole_of, :home_rate_of, :daily_rate_of
    private_constant :BASE_URL, :HOME_PATH, :DAILY_PATH, :PERIODS_PATH, :PAGE_SIZE, :MAX_PAGE, :COUNT_MAX,
      :YEAR_MONTH_RE, :HOME_FIELDS, :DAILY_FIELDS, :PERIOD_FIELDS, :FN_HOME, :FN_DAILY, :FN_PERIODS
  end
end
