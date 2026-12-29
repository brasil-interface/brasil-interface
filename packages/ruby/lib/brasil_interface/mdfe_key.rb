# frozen_string_literal: true

require_relative "transport_key"

module BrasilInterface
  # MDF-e access key: the NF-e layout, with the model 58 (mdfeKey.R1 to mdfeKey.R17).
  module MdfeKey
    # The fields of a valid MDF-e access key (mdfeKey.R6, mdfeKey.R7).
    MdfeKeyInfo = Data.define(:uf, :year_month, :issuer, :model, :series, :number, :emission_type, :numeric_code, :check_digit)
    # The fields `build` takes (mdfeKey.R11). The model is always 58, so the record has none.
    MdfeKeyInput = Data.define(:uf, :year_month, :issuer, :series, :number, :emission_type, :numeric_code)

    KIND = TransportKey.kind("mdfeKey", {"58" => %w[1 2 3]}, 2012)
    private_constant :KIND

    module_function

    # Return whether `value` is a valid MDF-e access key (mdfeKey.R1 to mdfeKey.R6).
    def valid?(value)
      TransportKey.valid?(KIND, value)
    end

    # Return the 44 characters in groups of four, separated by spaces (mdfeKey.R9). Checks the shape, not the check digit (C-SIG-2).
    def format(value)
      TransportKey.format(KIND, value)
    end

    # Return the 44-character canonical form (mdfeKey.R10). Checks the shape, not the check digit (C-SIG-2).
    def parse(value)
      TransportKey.parse(KIND, value)
    end

    # Return the fields of a valid MDF-e access key (mdfeKey.R6, mdfeKey.R7). Raises invalid_check_digit when the check digit is wrong.
    def get_info(value)
      MdfeKeyInfo.new(**TransportKey.get_info(KIND, value))
    end

    # Return an MDF-e access key built from its fields, with the check digit (mdfeKey.R11).
    def build(fields)
      TransportKey.build(KIND, fields, model: "58")
    end
  end
end
