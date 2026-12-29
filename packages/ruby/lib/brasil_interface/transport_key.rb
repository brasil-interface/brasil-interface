# frozen_string_literal: true

module BrasilInterface
  # The access keys of CT-e and MDF-e (cteKey, mdfeKey): the NF-e layout, with the models and the first year of each area.
  # Both areas number their rules the same way (R1 to R17), so the rules live here.
  module TransportKey
    # What differs between the areas: the prefix of their spec ids, their models with the emission types of each (R5, R16),
    # the first year of the document (R13) and the shape of the key (R1 to R4).
    Kind = Data.define(:domain, :models, :first_year, :shape)

    LAYOUT = /\A[0-9]{6}[A-Z0-9]{12}[0-9]{26}\z/
    MASK = "dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd dddd"
    UF = /\A(?:1[1-7]|2[1-9]|3[1235]|4[123]|5[0123])\z/ # R12: the 27 IBGE codes of the UFs
    YEAR_MONTH = /\A20[0-9]{2}-(?:0[1-9]|1[0-2])\z/
    PADDED_CPF = /\A000[0-9]{11}\z/
    ZEROS = /\A0+\z/
    SERIES = /\A[0-9]{1,3}\z/
    NUMBER = /\A(?!0+\z)[0-9]{1,9}\z/ # R15: not zero
    NUMERIC_CODE = /\A[0-9]{8}\z/

    # How `build` reads each field, in the order of the key (R11): the rule it breaks, and a reader that gives the characters
    # the field takes in the key, or nil. `model` is the model already read from the key, before this field.
    READERS = {
      uf: ["R12", ->(_kind, s, _model) { s if UF.match?(s) }],
      year_month: ["R13", ->(kind, s, _model) { s[2, 2] + s[5, 2] if YEAR_MONTH.match?(s) && s[0, 4].to_i >= kind.first_year }],
      issuer: ["R14", ->(_kind, s, _model) { issuer_of(s) }],
      model: ["R5", ->(kind, s, _model) { s if kind.models.key?(s) }],
      series: ["R15", ->(_kind, s, _model) { s.rjust(3, "0") if SERIES.match?(s) }],
      number: ["R15", ->(_kind, s, _model) { s.rjust(9, "0") if NUMBER.match?(s) }],
      emission_type: ["R16", ->(kind, s, model) { s if kind.models.fetch(model).include?(s) }],
      numeric_code: ["R17", ->(_kind, s, _model) { s if NUMERIC_CODE.match?(s) }]
    }.freeze #: Hash[Symbol, [String, ^(Kind, String, String) -> String?]]

    module_function

    # The kind of an area. Its shape is the layout; the model is checked after it (R5).
    def kind(domain, models, first_year)
      shape = Normalise::Shape.new(rule: "#{domain}.R4", separators: " ", pattern: LAYOUT, upper: true,
        steps: Normalise::Steps.new(symbol: "#{domain}.R2", alphabet: "#{domain}.R4", length: "#{domain}.R1", chars: /[A-Z0-9]/, size: 44))
      Kind.new(domain:, models:, first_year:, shape:)
    end

    # Return whether `value` is a valid key: the shape, the model (R5) and the check digit (R6).
    def valid?(kind, value)
      s = Normalise.canonical(value, kind.shape)
      !s.nil? && kind.models.key?(model_of(s)) && check_digit_ok?(s)
    end

    # Return the 44 characters in groups of four, separated by spaces (R9). Checks the shape and the model, not the check digit (C-SIG-2).
    def format(kind, value)
      Digits.mask(MASK, canonical!(kind, "#{kind.domain}.format", value))
    end

    # Return the 44-character canonical form (R10). Checks the shape and the model, not the check digit (C-SIG-2).
    def parse(kind, value)
      canonical!(kind, "#{kind.domain}.parse", value)
    end

    # Return the fields of a valid key (R6, R7). Raises invalid_check_digit (R6) when the check digit is wrong.
    def get_info(kind, value)
      fn = "#{kind.domain}.getInfo"
      s = canonical!(kind, fn, value)
      raise Error.new(:invalid_check_digit, fn, "#{kind.domain}.R6", "#{fn}: check digit does not match") unless check_digit_ok?(s)

      {
        uf: s[0, 2].to_s,
        year_month: "20#{s[2, 2]}-#{s[4, 2]}",
        issuer: s[6, 14].to_s,
        model: model_of(s),
        series: s[22, 3].to_s,
        number: s[25, 9].to_s,
        emission_type: s[34].to_s,
        numeric_code: s[35, 8].to_s,
        check_digit: s[43].to_s
      }
    end

    # Return the key from its fields, with the check digit (R11). The first wrong field raises invalid_argument, naming its
    # rule and its spec name. `model` is the model of an area that has just one, which its record does not have.
    def build(kind, fields, model: nil)
      fn = "#{kind.domain}.build"
      raise Error.bad_argument(fn, "fields", "#{kind.domain}.R11", "fields must be a record") unless fields.is_a?(Data)

      given = model ? fields.to_h.merge(model:) : fields.to_h
      body = +""
      READERS.each do |name, (rule, read)|
        field = Wire.camel(name)
        value = Normalise.text(given[name])
        text = value && read.call(kind, value, model_of(body))
        raise Error.bad_argument(fn, field, "#{kind.domain}.#{value ? rule : "R11"}", "bad #{field}") if text.nil?

        body << text
      end
      body + Digits.key_check_digit(body)
    end

    # The 14 characters of an issuer: a CNPJ, or a CPF after three zeros. Nil when it is neither, or all zeros (R14).
    def issuer_of(value)
      if Cnpj.valid?(value)
        company = Cnpj.parse(value)
        return ZEROS.match?(company) ? nil : company
      end
      person = PADDED_CPF.match?(value) ? value[3..] : value
      "000#{Cpf.parse(person)}" if Cpf.valid?(person)
    end

    # The 44-character canonical form of `value`, or invalid_input naming the rule it breaks: the shape (R1 to R4), then the model (R5).
    def canonical!(kind, fn, value)
      s = Normalise.canonical!(fn, value, kind.shape)
      return s if kind.models.key?(model_of(s))

      raise Error.new(:invalid_input, fn, "#{kind.domain}.R5", "#{fn}: the model is not one of this area's")
    end

    # Whether position 44 is the check digit of the first 43 characters (R6).
    def check_digit_ok?(s)
      Digits.key_check_digit(s[0, 43].to_s) == s[43].to_s
    end

    # The model of a key: positions 21-22, or of the body being built.
    def model_of(s)
      s[20, 2].to_s
    end

    private_class_method :issuer_of, :canonical!, :check_digit_ok?, :model_of
    private_constant :LAYOUT, :MASK, :UF, :YEAR_MONTH, :PADDED_CPF, :ZEROS, :SERIES, :NUMBER, :NUMERIC_CODE, :READERS
  end
end
