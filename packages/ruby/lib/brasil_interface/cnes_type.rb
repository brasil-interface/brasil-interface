# frozen_string_literal: true

require_relative "cnes_type_cnes_type"

module BrasilInterface
  # cnesType: CNES health facility type codes, 1 or 2 ASCII digits left-zero-padded to 2 digits, with the 39 codes
  # from Ministério da Saúde Open Data API (/cnes/tipounidades) (cnesType.R1 to R4).
  module CnesType
    # A CNES facility type record (cnesType.R3): the canonical 2-digit code and the verbatim description.
    CnesTypeInfo = Data.define(:code, :description)

    SHAPE = Normalise::Shape.new(rule: "cnesType.R1", separators: "", pattern: /\A[0-9]{1,2}\z/, upper: false)
    BY_CODE = Tables::CNES_TYPE_CNES_TYPE.to_h do |code, description|
      [code, CnesTypeInfo.new(code: code, description: description)]
    end.freeze

    module_function

    # Return whether `value` is one of the 39 CNES facility type codes, after R1 (cnesType.R2). Never raises.
    def valid?(value)
      !get(value).nil?
    end

    # Return the record of a code, or nil when R1 or R2 does not hold (cnesType.R3, C-NULL-1). Never raises.
    def get(value)
      key = Normalise.canonical(value, SHAPE)
      key && BY_CODE[key.rjust(2, "0")]
    end

    # Return all 39 records in ascending code order (cnesType.R4, C-NULL-2).
    def list
      BY_CODE.values
    end

    private_constant :SHAPE, :BY_CODE
  end
end
