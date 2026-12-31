# frozen_string_literal: true

module BrasilInterface
  # ANEEL Dados Abertos CKAN v3 client (aneel.R1 to R9).
  module Aneel
    TariffFlag = Data.define(:id, :generated_date, :competence_date, :flag_name, :additional_value)
    TariffFlagPage = Data.define(:items, :has_more)
    class AneelDatasetSearchQuery < Data.define(:query, :page)
      def initialize(query:, page: nil) = super
    end
    AneelDatasetSummary = Data.define(:id, :name, :title, :notes, :organization, :resource_count, :modified_at, :license_title)
    AneelDatasetPage = Data.define(:items, :has_more)

    BASE_URL = "https://dadosabertos.aneel.gov.br"
    RESOURCE_ID = "0591b8f6-fe54-437b-b72b-1aa2efd46e42"
    FLAG_PAGE_SIZE = 50
    DATASET_PAGE_SIZE = 20
    MAX_PAGE = 1_000_000
    WHOLE_MAX = 9_007_199_254_740_991

    module_function

    def list_tariff_flags(page = 1, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "aneel.listTariffFlags"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      valid_page = check_page(fn, page)
      offset = (valid_page - 1) * FLAG_PAGE_SIZE
      path = "/api/3/action/datastore_search?resource_id=#{RESOURCE_ID}&limit=#{FLAG_PAGE_SIZE}&offset=#{offset}"
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "aneel.R7", "#{fn}: HTTP 404") if reply.status == 404

      result = envelope_of(fn, reply.text, client.number_key)
      total = whole_of(fn, Apis::Item.new(fn, result, client.number_key), "total")
      items = Apis::Item.array_of(fn, result["records"]).map { |raw| flag_of(fn, raw, client.number_key) }
      TariffFlagPage.new(items:, has_more: offset + items.length < total)
    end

    def search_datasets(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "aneel.searchDatasets"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      raise ApiError.bad_argument(fn, "query", "aneel.R4", "query must be an AneelDatasetSearchQuery") unless query.is_a?(AneelDatasetSearchQuery)

      text = query_text_of(fn, query.query)
      page = query.page.nil? ? 1 : check_page(fn, query.page)
      start = (page - 1) * DATASET_PAGE_SIZE
      encoded = text.b.gsub(/[^A-Za-z0-9_.~-]/) { |byte| format("%%%02X", byte.ord) }
      path = "/api/3/action/package_search?q=#{encoded}&rows=#{DATASET_PAGE_SIZE}&start=#{start}"
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "aneel.R7", "#{fn}: HTTP 404") if reply.status == 404

      result = envelope_of(fn, reply.text, client.number_key)
      count = whole_of(fn, Apis::Item.new(fn, result, client.number_key), "count")
      items = Apis::Item.array_of(fn, result["results"]).map { |raw| dataset_of(fn, raw, client.number_key) }
      AneelDatasetPage.new(items:, has_more: start + items.length < count)
    end

    def check_page(fn, page)
      unless page.is_a?(Integer) && page >= 1 && page <= MAX_PAGE
        raise ApiError.bad_argument(fn, "page", "aneel.R1", "page must be an integer from 1 to 1000000")
      end

      page
    end

    def query_text_of(fn, value)
      raise ApiError.bad_argument(fn, "query", "aneel.R4", "query is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.new(:invalid_input, fn, "aneel.R4", "#{fn}: query is not valid text", field: "query") if Apis::Http.text(value).nil?

      text = Apis::Text.trimmed(value)
      raise ApiError.bad_argument(fn, "query", "aneel.R4", "query is empty") if text.empty?

      text
    end

    def envelope_of(fn, body_text, number_key)
      body = Apis::Http.json_of(body_text, number_key:)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Hash) && body["success"] == true && body["result"].is_a?(Hash)

      body["result"]
    end

    # A whole number from 0 to 2^53 - 1, from its decimal text, so 144.0 is 144 (aneel.R3, aneel.R6).
    def whole_of(fn, row, name)
      text = row.decimal(name)
      raise Apis::Http.mismatch(fn) unless text.match?(/\A[0-9]+\z/) && text.to_i <= WHOLE_MAX

      text.to_i
    end

    def opt_text(fn, raw, key)
      raise Apis::Http.mismatch(fn) unless raw.key?(key)

      value = raw[key]
      return nil if value.nil?
      raise Apis::Http.mismatch(fn) unless value.is_a?(String)

      value
    end

    def iso_date(fn, row, key)
      text = row.text(key)
      raise Apis::Http.mismatch(fn) if Apis::IsoDate.parse_day(text).nil?

      text
    end

    def flag_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash)

      row = Apis::Item.new(fn, raw, number_key)
      TariffFlag.new(
        id: whole_of(fn, row, "_id"),
        generated_date: iso_date(fn, row, "DatGeracaoConjuntoDados"),
        competence_date: iso_date(fn, row, "DatCompetencia"),
        flag_name: row.text("NomBandeiraAcionada"),
        additional_value: row.text("VlrAdicionalBandeira")
      )
    end

    def org_title(fn, raw)
      raise Apis::Http.mismatch(fn) unless raw.key?("organization")

      org = raw["organization"]
      return nil if org.nil?
      raise Apis::Http.mismatch(fn) unless org.is_a?(Hash)

      opt_text(fn, org, "title")
    end

    def dataset_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash)

      row = Apis::Item.new(fn, raw, number_key)
      AneelDatasetSummary.new(
        id: row.text("id"),
        name: row.text("name"),
        title: row.text("title"),
        notes: opt_text(fn, raw, "notes"),
        organization: org_title(fn, raw),
        resource_count: whole_of(fn, row, "num_resources"),
        modified_at: opt_text(fn, raw, "metadata_modified"),
        license_title: opt_text(fn, raw, "license_title")
      )
    end

    private_class_method :check_page, :query_text_of, :envelope_of, :whole_of, :opt_text, :iso_date, :flag_of, :org_title, :dataset_of
    private_constant :BASE_URL, :RESOURCE_ID, :FLAG_PAGE_SIZE, :DATASET_PAGE_SIZE, :MAX_PAGE, :WHOLE_MAX
  end
end
