# frozen_string_literal: true

module BrasilInterface
  # TCE-SP Transparência API: municipalities and monthly revenues (tceSp.R1 to R8).
  # Monetary amounts (`amount`) stay verbatim in Brazilian format (e.g. "3.792,38").
  module TceSp
    TceSpMunicipality = Data.define(:slug, :name)
    RevenueQuery = Data.define(:municipality, :year, :month)
    Revenue = Data.define(:agency, :month, :source, :application, :heading, :subheading, :amount)

    BASE_URL = "https://transparencia.tce.sp.gov.br"
    SLUG_RE = /\A[a-z0-9]+(-[a-z0-9]+)*\z/
    YEAR_MIN = 2014
    YEAR_MAX = 2100
    MONTH_MIN = 1
    MONTH_MAX = 12

    module_function

    # Lists São Paulo municipalities audited by TCE-SP, sorted ascending by slug (R3).
    def list_municipalities(base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "tceSp.listMunicipalities"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      body = Apis::Http.get_json(client, "/api/json/municipios")
      Apis::Item.list(fn, body).map { |raw| municipality_of(raw) }.sort_by(&:slug)
    end

    # Lists monthly revenues for a TCE-SP municipality in server order (R4).
    # `amount` stays verbatim in Brazilian format (e.g. "3.792,38"), without numeric conversion.
    def list_revenues(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "tceSp.listRevenues"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      municipality, year, month = validate_query(fn, query)
      body = Apis::Http.get_json(client, "/api/json/receitas/#{municipality}/#{year}/#{month}")
      Apis::Item.list(fn, body).map { |raw| revenue_of(raw) }
    end

    def validate_query(fn, query)
      raise ApiError.bad_argument(fn, "query", "tceSp.R2", "query must be a RevenueQuery") unless query.is_a?(RevenueQuery)

      [
        validate_municipality(fn, query.municipality),
        validate_int(fn, query.year, "year", YEAR_MIN, YEAR_MAX),
        validate_int(fn, query.month, "month", MONTH_MIN, MONTH_MAX)
      ]
    end

    def validate_municipality(fn, raw)
      raise ApiError.bad_argument(fn, "municipality", "tceSp.R2", "municipality must be a string") unless raw.is_a?(String)
      raise ApiError.bad_argument(fn, "municipality", "tceSp.R2", "municipality exceeds 256 code points") unless Apis::Text.within_cap?(raw)

      slug = Apis::Text.trimmed(raw).downcase(:ascii)
      return slug if SLUG_RE.match?(slug)

      raise ApiError.bad_argument(fn, "municipality", "tceSp.R2", "municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$")
    end

    def validate_int(fn, raw, field, lo, hi)
      raise ApiError.bad_argument(fn, field, "tceSp.R2", "#{field} must be an integer") unless raw.is_a?(Integer)
      return raw if raw.between?(lo, hi)

      raise ApiError.bad_argument(fn, field, "tceSp.R2", "#{field} must be between #{lo} and #{hi}")
    end

    def municipality_of(raw)
      TceSpMunicipality.new(slug: raw.text("municipio"), name: raw.text("municipio_extenso"))
    end

    def revenue_of(raw)
      Revenue.new(
        agency: raw.text("orgao"),
        month: raw.text("mes"),
        source: raw.text("ds_fonte_recurso"),
        application: raw.text("ds_cd_aplicacao_fixo"),
        heading: raw.text("ds_alinea"),
        subheading: raw.text("ds_subalinea"),
        amount: raw.text("vl_arrecadacao")
      )
    end

    private_class_method :validate_query, :validate_municipality, :validate_int, :municipality_of, :revenue_of
    private_constant :BASE_URL, :SLUG_RE, :YEAR_MIN, :YEAR_MAX, :MONTH_MIN, :MONTH_MAX
  end
end
