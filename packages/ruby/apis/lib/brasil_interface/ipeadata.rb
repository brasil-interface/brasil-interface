# frozen_string_literal: true

module BrasilInterface
  # IPEADATA OData v4 client: series metadata and observations (ipeadata.R1 to R8).
  module Ipeadata
    # Metadata of one IPEADATA series (ipeadata.R3).
    SeriesMetadata = Data.define(:code, :name, :comment, :updated_at, :base, :source_acronym,
      :source_name, :source_url, :frequency, :unit, :multiplier, :status, :theme_code, :country_code, :numeric)

    # One observation of an IPEADATA time series (ipeadata.R4).
    SeriesValue = Data.define(:code, :date, :value, :territory_level, :territory_code)

    BASE_URL = "https://www.ipeadata.gov.br"
    API_PREFIX = "/api/odata4"
    META_FIELDS = %w[SERCODIGO SERNOME SERCOMENTARIO SERATUALIZACAO BASNOME FNTSIGLA FNTNOME FNTURL
      PERNOME UNINOME MULNOME SERSTATUS TEMCODIGO PAICODIGO SERNUMERICA].freeze
    VALUE_FIELDS = %w[SERCODIGO VALDATA VALVALOR NIVNOME TERCODIGO].freeze
    INT32_MIN = -2_147_483_648
    INT32_MAX = 2_147_483_647
    MAX_EXP = 324
    DECIMAL_TOKEN = /\A(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?\z/
    DATE_PREFIX = /\A([0-9]{4}-[0-9]{2}-[0-9]{2})(?:\z|T)/

    module_function

    # Metadata of one series by code, or nil when not found (R3, R5).
    def get_metadata(series_code, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "ipeadata.getMetadata"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      code = encode_literal(series_code_of(fn, series_code))
      rows = fetch_value_list(fn, client, "#{API_PREFIX}/Metadados('#{code}')")
      return nil if rows.empty?
      raise Apis::Http.mismatch(fn) unless rows.size == 1

      metadata_of(fn, rows[0], client.number_key)
    end

    # Every observation of one series by code, in service order (R4, R5).
    def get_values(series_code, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      fn = "ipeadata.getValues"
      client = Apis::Http.client(fn, BASE_URL, base_url:, timeout:, user_agent:)
      code = encode_literal(series_code_of(fn, series_code))
      rows = fetch_value_list(fn, client, "#{API_PREFIX}/ValoresSerie(SERCODIGO='#{code}')")
      rows.map { |raw| value_of(fn, raw, client.number_key) }
    end

    def fetch_value_list(fn, client, path)
      reply = Apis::Http.get(client, path)
      raise ApiError.new(:not_found, fn, "ipeadata.R6", "#{fn}: HTTP 404") if reply.status == 404

      body = Apis::Http.json_of(reply.text, number_key: client.number_key)
      raise Apis::Http.mismatch(fn) unless body.is_a?(Hash)

      Apis::Item.array_of(fn, body["value"])
    end

    def series_code_of(fn, value)
      raise ApiError.bad_argument(fn, "seriesCode", "ipeadata.R1", "seriesCode is over 256 code points") unless Apis::Text.within_cap?(value)
      raise ApiError.new(:invalid_input, fn, "ipeadata.R1", "#{fn}: seriesCode is not valid text", field: "seriesCode") if Apis::Http.text(value).nil?

      text = Apis::Text.trimmed(value)
      raise ApiError.bad_argument(fn, "seriesCode", "ipeadata.R1", "seriesCode is empty") if text.empty?

      text
    end

    def encode_literal(text)
      text.gsub("'", "''").b.gsub(/[^A-Za-z0-9_.~-]/) { |byte| format("%%%02X", byte.ord) }
    end

    def opt_bool(fn, raw, name)
      value = raw[name]
      return nil if value.nil?
      raise Apis::Http.mismatch(fn) unless value == true || value == false

      value
    end

    def req_int32(fn, row, name)
      text = row.decimal(name)
      raise Apis::Http.mismatch(fn) unless text.match?(/\A(?:0|-?[1-9][0-9]*)\z/)

      n = text.to_i
      raise Apis::Http.mismatch(fn) if n < INT32_MIN || n > INT32_MAX

      n
    end

    def plain_decimal(fn, row, raw, name)
      return nil if raw[name].nil?

      token = row.number_text(raw[name])
      match = token && DECIMAL_TOKEN.match(token)
      raise Apis::Http.mismatch(fn) unless match

      sign = match[1] || ""
      int_part = match[2] || raise(Apis::Http.mismatch(fn))
      frac = match[3] || ""
      exp_str = match[4]
      exp = exp_str ? exp_str.to_i : 0
      raise Apis::Http.mismatch(fn) if exp.abs > MAX_EXP

      digits = int_part + frac
      point = int_part.length + exp
      out =
        if point <= 0
          "0.#{"0" * (-point)}#{digits}"
        elsif point >= digits.length
          "#{digits}#{"0" * (point - digits.length)}"
        else
          "#{digits[0, point]}.#{digits[point..]}"
        end
      if out.include?(".")
        parts = out.split(".", 2)
        head = (parts[0] || "").sub(/\A0+/, "")
        head = "0" if head.empty?
        tail = (parts[1] || "").sub(/0+\z/, "")
        out = tail.empty? ? head : "#{head}.#{tail}"
      else
        out = out.sub(/\A0+/, "")
        out = "0" if out.empty?
      end
      (out == "0") ? "0" : "#{sign}#{out}"
    end

    def iso_date_prefix(fn, row, name)
      text = row.text(name)
      match = DATE_PREFIX.match(text)
      raise Apis::Http.mismatch(fn) unless match

      day = match[1]
      raise Apis::Http.mismatch(fn) if Apis::IsoDate.parse_day(day).nil?

      day
    end

    def metadata_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && META_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      SeriesMetadata.new(
        code: row.text("SERCODIGO"),
        name: row.opt_text("SERNOME"),
        comment: row.opt_text("SERCOMENTARIO"),
        updated_at: row.opt_text("SERATUALIZACAO"),
        base: row.opt_text("BASNOME"),
        source_acronym: row.opt_text("FNTSIGLA"),
        source_name: row.opt_text("FNTNOME"),
        source_url: row.opt_text("FNTURL"),
        frequency: row.opt_text("PERNOME"),
        unit: row.opt_text("UNINOME"),
        multiplier: row.opt_text("MULNOME"),
        status: row.opt_text("SERSTATUS"),
        theme_code: req_int32(fn, row, "TEMCODIGO"),
        country_code: row.opt_text("PAICODIGO"),
        numeric: opt_bool(fn, raw, "SERNUMERICA")
      )
    end

    def value_of(fn, raw, number_key)
      raise Apis::Http.mismatch(fn) unless raw.is_a?(Hash) && VALUE_FIELDS.all? { |name| raw.key?(name) }

      row = Apis::Item.new(fn, raw, number_key)
      SeriesValue.new(
        code: row.text("SERCODIGO"),
        date: iso_date_prefix(fn, row, "VALDATA"),
        value: plain_decimal(fn, row, raw, "VALVALOR"),
        territory_level: row.text("NIVNOME"),
        territory_code: row.text("TERCODIGO")
      )
    end

    private_class_method :fetch_value_list, :series_code_of, :encode_literal, :opt_bool,
      :req_int32, :plain_decimal, :iso_date_prefix, :metadata_of, :value_of
    private_constant :BASE_URL, :API_PREFIX, :META_FIELDS, :VALUE_FIELDS, :INT32_MIN,
      :INT32_MAX, :MAX_EXP, :DECIMAL_TOKEN, :DATE_PREFIX
  end
end
