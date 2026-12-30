# frozen_string_literal: true

require_relative "nfe_rejection_nfe_rejection"

module BrasilInterface
  # nfeRejection: NF-e/NFC-e SEFAZ status and rejection codes (cStat), three or four digits, with the 1,113 codes of
  # MOC 7.0 Anexo I and in-force NTs through 2026-12-24 (including NT 2025.002 v1.62) (nfeRejection.R1 to R3).
  module NfeRejection
    # The record of a cStat code (nfeRejection.R3): the code, the category (processing, rejected, or denied), the
    # official message, and optional actionable fix guidance.
    NfeRejectionInfo = Data.define(:code, :category, :message, :fix)

    # C-NORM-3: the ASCII space is the only separator. Any other character is invalid (R1).
    SHAPE = Normalise::Shape.new(rule: "nfeRejection.R1", separators: " ", pattern: /\A[0-9]{3,4}\z/, upper: false)
    BY_CODE = Tables::NFE_REJECTION_NFE_REJECTION.to_h do |code, category, message, fix|
      [code, NfeRejectionInfo.new(code: code, category: category, message: message, fix: fix)]
    end.freeze

    module_function

    # Return whether `value` is one of the 1,113 codes of the table, after R1 (R2). False can also mean a newer SEFAZ
    # code not yet in the bundled table.
    def valid?(value)
      !get(value).nil?
    end

    # Return the record of a code, or nil when the value is not in the bundled table (R3, C-NULL-1). Nil can also mean
    # a newer SEFAZ code not yet in the bundled table. Never raises.
    def get(value)
      BY_CODE[Normalise.canonical(value, SHAPE)]
    end

    private_constant :SHAPE, :BY_CODE
  end
end
