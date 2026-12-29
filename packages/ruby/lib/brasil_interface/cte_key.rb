# frozen_string_literal: true

require_relative "transport_key"

module BrasilInterface
  # CT-e access key: the NF-e layout, with a model of 57 (CT-e), 64 (GTV-e) or 67 (CT-e OS) (cteKey.R1 to cteKey.R17).
  module CteKey
    # The fields of a valid CT-e access key (cteKey.R6, cteKey.R7).
    CteKeyInfo = Data.define(:uf, :year_month, :issuer, :model, :series, :number, :emission_type, :numeric_code, :check_digit)
    # The fields `build` takes (cteKey.R11). Every field is required; a field that is missing or null breaks its rule.
    CteKeyInput = Data.define(:uf, :year_month, :issuer, :model, :series, :number, :emission_type, :numeric_code)

    KIND = TransportKey.kind("cteKey", {"57" => %w[1 3 4 5 7 8], "64" => %w[1 2 7 8], "67" => %w[1 5 7 8]}, 2009)
    private_constant :KIND

    module_function

    # Return whether `value` is a valid CT-e access key (cteKey.R1 to cteKey.R6).
    def valid?(value)
      TransportKey.valid?(KIND, value)
    end

    # Return the 44 characters in groups of four, separated by spaces (cteKey.R9). Checks the shape, not the check digit (C-SIG-2).
    def format(value)
      TransportKey.format(KIND, value)
    end

    # Return the 44-character canonical form (cteKey.R10). Checks the shape, not the check digit (C-SIG-2).
    def parse(value)
      TransportKey.parse(KIND, value)
    end

    # Return the fields of a valid CT-e access key (cteKey.R6, cteKey.R7). Raises invalid_check_digit when the check digit is wrong.
    def get_info(value)
      CteKeyInfo.new(**TransportKey.get_info(KIND, value))
    end

    # Return a CT-e access key built from its fields, with the check digit (cteKey.R11).
    def build(fields)
      TransportKey.build(KIND, fields)
    end
  end
end
