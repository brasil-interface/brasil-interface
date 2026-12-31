# frozen_string_literal: true

module BrasilInterface
  # BNDES Dados Abertos CKAN v3 catalog client (bndes.R1 to R8).
  module Bndes
    # Absent and nil optional fields are nil.
    class BndesDatasetSearchQuery < Data.define(:query, :page)
      def initialize(query:, page: nil)
        super
      end
    end

    BndesDatasetSummary = Data.define(:id, :name, :title, :notes, :link, :organization, :modified_at, :resource_count)
    BndesDatasetPage = Data.define(:items, :has_more)
    BndesDatasetResource = Data.define(:id, :name, :format, :resource_link, :description, :size, :last_modified)
    BndesDataset = Data.define(:id, :name, :title, :notes, :link, :organization, :license_title, :modified_at, :tags, :resources)

    BASE_URL = "https://dadosabertos.bndes.gov.br"
    PAGE_SIZE = 20
    COUNT_MAX = 9_007_199_254_740_991
    MAX_PAGE = COUNT_MAX / PAGE_SIZE

    module_function

    def search_datasets(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "bndes.searchDatasets"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      text, page = parse_query(fn, query)
      start = (page - 1) * PAGE_SIZE
      path = "/api/3/action/package_search?q=#{encode(text)}&rows=#{PAGE_SIZE}&start=#{start}"
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "C-ERR-2", "#{fn}: HTTP 404") if reply.status == 404

      result = envelope(fn, reply.text, client.number_key)
      count = whole(fn, result, "count")
      rows = Apis::Item.array_of(fn, result["results"])
      items = rows.map { |raw| summary_of(fn, raw, client.number_key) }
      BndesDatasetPage.new(items:, has_more: start + items.size < count)
    end

    def get_dataset(name, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "bndes.getDataset"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      text = clean_text(fn, "name", "bndes.R2", name, as_input: true)
      reply = Apis::Http.get(client, "/api/3/action/package_show?id=#{encode(text)}")
      return nil if reply.status == 404

      result = envelope(fn, reply.text, client.number_key)
      tags = Apis::Item.array_of(fn, result["tags"]).map { |t| Apis::Item.new(fn, t, client.number_key).text("name") }
      resources = Apis::Item.array_of(fn, result["resources"]).map { |r| resource_of(fn, r, client.number_key) }
      item = Apis::Item.new(fn, result, client.number_key)
      BndesDataset.new(id: item.text("id"), name: item.text("name"), title: item.text("title"), notes: opt_str(fn, result, "notes"),
        link: opt_link(fn, result, "url"), organization: org_title(fn, result), license_title: opt_str(fn, result, "license_title"),
        modified_at: opt_str(fn, result, "metadata_modified"), tags:, resources:)
    end

    def encode(text)
      text.b.gsub(/[^A-Za-z0-9_.~-]/) { |byte| format("%%%02X", byte.ord) }
    end

    def clean_text(fn, field, rule, value, as_input:)
      unless Apis::Text.within_cap?(value)
        raise ApiError.bad_argument(fn, field, rule, "#{field} is over 256 code points")
      end
      if Apis::Http.text(value).nil?
        raise as_input ? ApiError.new(:invalid_input, fn, rule, "#{fn}: #{field} is not valid text", field:) : ApiError.bad_argument(fn, field, rule, "#{field} is not valid text")
      end

      text = Apis::Text.trimmed(value)
      raise ApiError.bad_argument(fn, field, rule, "#{field} is empty") if text.empty?

      text
    end

    def parse_query(fn, query)
      raise ApiError.bad_argument(fn, "query", "bndes.R1", "query must be a BndesDatasetSearchQuery") unless query.is_a?(BndesDatasetSearchQuery)

      text = clean_text(fn, "query", "bndes.R1", query.query, as_input: false)
      page = query.page
      return [text, 1] if page.nil?
      raise ApiError.bad_argument(fn, "page", "bndes.R1", "page is out of range") unless page.is_a?(Integer) && page >= 1 && page <= MAX_PAGE

      [text, page]
    end

    def envelope(fn, text, _number_key)
      body = Apis::Http.signed_json_of(text)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Hash) && body["success"] == true && body["result"].is_a?(Hash)

      body["result"]
    end

    def opt_str(fn, obj, key)
      raise Apis::Http.mismatch(fn) unless obj.key?(key)

      value = obj[key]
      return nil if value.nil?
      raise Apis::Http.mismatch(fn) unless value.is_a?(String)

      value
    end

    def opt_link(fn, obj, key)
      value = opt_str(fn, obj, key)
      (value == "") ? nil : value
    end

    def whole(fn, obj, key)
      raise Apis::Http.mismatch(fn) unless obj.key?(key)

      value = obj[key]
      raise Apis::Http.mismatch(fn) unless value.is_a?(Integer) && value >= 0 && value <= COUNT_MAX

      value
    end

    def opt_whole(fn, obj, key)
      raise Apis::Http.mismatch(fn) unless obj.key?(key)

      obj[key].nil? ? nil : whole(fn, obj, key)
    end

    def org_title(fn, obj)
      raise Apis::Http.mismatch(fn) unless obj.key?("organization")

      org = obj["organization"]
      return nil if org.nil?
      raise Apis::Http.mismatch(fn) unless org.is_a?(Hash) && org["title"].is_a?(String)

      org["title"]
    end

    def summary_of(fn, raw, number_key)
      item = Apis::Item.new(fn, raw, number_key)
      BndesDatasetSummary.new(id: item.text("id"), name: item.text("name"), title: item.text("title"),
        notes: opt_str(fn, raw, "notes"), link: opt_link(fn, raw, "url"), organization: org_title(fn, raw),
        modified_at: opt_str(fn, raw, "metadata_modified"), resource_count: whole(fn, raw, "num_resources"))
    end

    def resource_of(fn, raw, number_key)
      item = Apis::Item.new(fn, raw, number_key)
      BndesDatasetResource.new(id: item.text("id"), name: item.text("name"), format: item.text("format"),
        resource_link: opt_link(fn, raw, "url"), description: opt_str(fn, raw, "description"),
        size: opt_whole(fn, raw, "size"), last_modified: opt_str(fn, raw, "last_modified"))
    end

    private_class_method :encode, :clean_text, :parse_query, :envelope, :opt_str, :opt_link, :whole, :opt_whole,
      :org_title, :summary_of, :resource_of
    private_constant :BASE_URL, :PAGE_SIZE, :COUNT_MAX, :MAX_PAGE
  end
end
