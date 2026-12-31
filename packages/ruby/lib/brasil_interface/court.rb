# frozen_string_literal: true

require_relative "court_court"

module BrasilInterface
  # Court: the 107 J.TR court codes of the CNJ case number, with name and acronym (court.R1 to R7).
  module Court
    # A court or body (court.R6): branch is the J, court is the TR, and code is both, with no separator.
    CourtInfo = Data.define(:code, :branch, :court, :acronym, :name)

    SHAPE = Normalise::Shape.new(rule: "court.R4", separators: ". -", pattern: /\A[0-9]{3}\z/, upper: false)

    module_function

    # Return whether `value` is one of the 107 codes (court.R5). Never raises.
    def valid?(value)
      !get(value).nil?
    end

    # Return the court of a J.TR code, or nil when it is not one of the 107 codes (court.R6, C-NULL-1). Never raises.
    def get(value)
      key = Normalise.canonical(value, SHAPE)
      row = key && Tables::COURT_COURT.find { |cells| cells.first == key }
      row && info(row)
    end

    # Return the 107 courts and bodies, in ascending code order (court.R7).
    def list
      Tables::COURT_COURT.map { |row| info(row) }
    end

    def info(row)
      code, branch, court, acronym, name = row
      CourtInfo.new(code:, branch:, court:, acronym:, name:)
    end

    private_class_method :info
    private_constant :SHAPE
  end
end
