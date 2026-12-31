# frozen_string_literal: true

module BrasilInterface
  # IBGE SIDRA aggregate tables client (ibgeSidra.R1 to R8).
  module IbgeSidra
    # One classification filter passed in SidraQuery#classifications (ibgeSidra.R1, R2).
    SidraClassificationFilter = Data.define(:id, :categories)

    # Query parameters for an IBGE SIDRA aggregate table (ibgeSidra.R1, R2).
    # Absent and nil optional fields are nil.
    class SidraQuery < Data.define(:table, :territory_level, :territory, :variable, :period, :classifications)
      def initialize(table:, territory_level:, territory:, variable:, period:, classifications: nil)
        super
      end
    end

    # One classification dimension returned on a SIDRA data row (ibgeSidra.R4).
    SidraCategory = Data.define(:classification, :code, :name)

    # One data row returned by IBGE SIDRA (ibgeSidra.R4, R5).
    SidraValue = Data.define(:level_code, :level_name, :territory_code, :territory_name, :variable_code,
      :variable_name, :period_code, :period_name, :unit_code, :unit_name, :classifications, :value, :status, :range_code)

    FN = "ibgeSidra.query"
    BASE_URL = "https://apisidra.ibge.gov.br"
    MAX_CLASSIFICATIONS = 10
    HEADER_NC = "Nível Territorial (Código)"
    HEADER_V = "Valor"
    FILTER_KEYS = %w[id categories].freeze
    DIGITS = /\A[0-9]+\z/
    TERRITORY = /\A(?:all|[0-9]+(?:[,-][0-9]+)*)\z/
    VARIABLE = /\A(?:all|allxp|[0-9]+(?:,[0-9]+)*)\z/
    PERIOD = /\A(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)\z/
    DECIMAL = /\A-?[0-9]+(?:\.[0-9]+)?\z/
    RANGE_CODE = /\A[A-WY-Z]\z/
    DIM_NAME = /\AD([0-9]+)N\z/
    SPECIAL_MARKS = {
      "-" => "zero",
      ".." => "not_applicable",
      "..." => "not_available",
      "X" => "suppressed"
    }.freeze

    module_function

    # Queries an IBGE SIDRA aggregate table. Live API enforces a limit of 100,000 values per request.
    def query(query, base_url: BASE_URL, timeout: Apis::Http::DEFAULT_TIMEOUT, user_agent: Apis::Http::USER_AGENT)
      client = Apis::Http.client(FN, BASE_URL, base_url:, timeout:, user_agent:)
      raise ApiError.bad_argument(FN, "query", "ibgeSidra.R1", "query must be a SidraQuery") unless query.is_a?(SidraQuery)

      table = check_text("table", query.table, DIGITS)
      level = check_text("territoryLevel", query.territory_level, DIGITS)
      territory = check_text("territory", query.territory, TERRITORY)
      variable = check_text("variable", query.variable, VARIABLE)
      period = check_text("period", query.period, PERIOD)
      classifications = check_classifications(query.classifications)

      encoded_period = period.gsub(" ", "%20")
      path = "/values/t/#{table}/n#{level}/#{territory}/v/#{variable}/p/#{encoded_period}"
      classifications.each { |cid, cats| path = "#{path}/c#{cid}/#{cats}" }
      reply = Apis::Http.get(client, path, refusal: Apis::Http::Refusal.new(field: "query", rule: "ibgeSidra.R6"))
      raise ApiError.new(:not_found, FN, "ibgeSidra.R6", "#{FN}: HTTP 404") if reply.status == 404

      parse_body(Apis::Http.json_of(reply.text))
    end

    def check_text(field, value, pattern)
      raise ApiError.bad_argument(FN, field, "ibgeSidra.R1", "#{field} must be valid text") unless value.is_a?(String) && Apis::Http.text(value)
      raise ApiError.bad_argument(FN, field, "ibgeSidra.R1", "#{field} is over 256 code points") unless Apis::Text.within_cap?(value)

      text = Apis::Text.trimmed(value)
      raise ApiError.bad_argument(FN, field, "ibgeSidra.R1", "#{field} is empty") if text.empty?
      raise ApiError.bad_argument(FN, field, "ibgeSidra.R2", "#{field} has an invalid SIDRA value") unless pattern.match?(text)

      text
    end

    def check_classifications(raw)
      return [] if raw.nil?
      raise ApiError.bad_argument(FN, "classifications", "ibgeSidra.R1", "classifications must be a list") unless raw.is_a?(Array)
      raise ApiError.bad_argument(FN, "classifications", "ibgeSidra.R2", "classifications accepts at most #{MAX_CLASSIFICATIONS} entries") if raw.length > MAX_CLASSIFICATIONS

      raw.map { |item| check_filter(item) }
    end

    def check_filter(item)
      if item.is_a?(SidraClassificationFilter)
        return [check_text("id", item.id, DIGITS), check_text("categories", item.categories, TERRITORY)]
      end
      raise ApiError.bad_argument(FN, "classifications", "ibgeSidra.R1", "entry must be an object") unless item.is_a?(Hash)

      unknown = item.keys - FILTER_KEYS
      raise ApiError.bad_argument(FN, unknown.first, "C-OPT-1", "unknown field #{unknown.first}") unless unknown.empty?

      [check_text("id", item["id"], DIGITS), check_text("categories", item["categories"], TERRITORY)]
    end

    def req_str(row, key)
      value = row[key]
      raise Apis::Http.mismatch(FN) unless value.is_a?(String)

      value
    end

    def opt_str(row, key)
      value = row[key]
      return nil if value.nil?
      raise Apis::Http.mismatch(FN) unless value.is_a?(String)

      value.empty? ? nil : value
    end

    def classification_slots(header)
      slots = [] #: Array[[Integer, String]]
      header.each do |key, value|
        match = DIM_NAME.match(key)
        next unless match

        index = match[1].to_i
        next if index < 4
        raise Apis::Http.mismatch(FN) unless value.is_a?(String)

        slots << [index, value]
      end
      slots.sort_by(&:first)
    end

    def parse_body(body)
      raise Apis::Http.mismatch(FN) unless body.is_a?(Array) && !body.empty?

      header = body[0]
      raise Apis::Http.mismatch(FN) unless header.is_a?(Hash) && header["NC"] == HEADER_NC && header["V"] == HEADER_V

      slots = classification_slots(header)
      body.drop(1).map { |row| parse_row(row, slots) }
    end

    def parse_row(row, slots)
      raise Apis::Http.mismatch(FN) unless row.is_a?(Hash)

      raw_v = req_str(row, "V")
      if SPECIAL_MARKS.key?(raw_v)
        value = nil
        status = SPECIAL_MARKS[raw_v]
        range_code = nil
      elsif RANGE_CODE.match?(raw_v)
        value = nil
        status = "range"
        range_code = raw_v
      elsif DECIMAL.match?(raw_v)
        value = raw_v
        status = nil
        range_code = nil
      else
        raise Apis::Http.mismatch(FN)
      end

      classifications = slots.map do |idx, label|
        SidraCategory.new(classification: label, code: req_str(row, "D#{idx}C"), name: req_str(row, "D#{idx}N"))
      end

      SidraValue.new(
        level_code: req_str(row, "NC"), level_name: req_str(row, "NN"),
        territory_code: req_str(row, "D1C"), territory_name: req_str(row, "D1N"),
        variable_code: req_str(row, "D2C"), variable_name: req_str(row, "D2N"),
        period_code: req_str(row, "D3C"), period_name: req_str(row, "D3N"),
        unit_code: opt_str(row, "MC"), unit_name: opt_str(row, "MN"),
        classifications:, value:, status:, range_code:
      )
    end

    private_class_method :check_text, :check_classifications, :check_filter, :req_str, :opt_str, :classification_slots, :parse_body, :parse_row
    private_constant :FN, :BASE_URL, :MAX_CLASSIFICATIONS, :HEADER_NC, :HEADER_V, :FILTER_KEYS, :DIGITS, :TERRITORY, :VARIABLE, :PERIOD, :DECIMAL, :RANGE_CODE, :DIM_NAME, :SPECIAL_MARKS
  end
end
