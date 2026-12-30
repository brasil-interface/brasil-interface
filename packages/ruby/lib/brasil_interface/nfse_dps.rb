# frozen_string_literal: true

module BrasilInterface
  # National NFS-e DPS 45-character identifier (TSIdDPS, v1.01 and v1.02; nfseDps.R1 to nfseDps.R3).
  module NfseDps
    # The fields `build_id` takes (nfseDps.R3).
    NfseDpsIdInput = Data.define(:municipality_code, :insc_type, :insc, :series, :number)

    # The fields of a valid NFS-e DPS identifier (nfseDps.R2).
    NfseDpsIdInfo = Data.define(:municipality_code, :insc_type, :insc, :series, :number)

    SHAPE = Normalise::Shape.new(
      rule: "nfseDps.R1",
      separators: " ",
      upper: true,
      pattern: /\ADPS[0-9]{7}(?:1000[0-9]{11}|2[0-9A-Z]{14})[0-9]{20}\z/
    )
    SEVEN_DIGITS = /\A[0-9]{7}\z/
    ELEVEN_DIGITS = /\A[0-9]{11}\z/
    FOURTEEN_ALNUM = /\A[0-9A-Z]{14}\z/
    SERIES_DIGITS = /\A[0-9]{1,5}\z/
    NUMBER_DIGITS = /\A[0-9]{1,15}\z/

    module_function

    # Return whether `value` is a valid 45-char NFS-e Nacional DPS identifier (nfseDps.R1).
    def valid_id?(value)
      !Normalise.canonical(value, SHAPE).nil?
    end

    # Parse a valid 45-char DPS identifier into its fields (nfseDps.R1, nfseDps.R2).
    def parse_id(value)
      s = Normalise.canonical!("nfseDps.parseId", value, SHAPE)
      municipality_code = s[3, 7].to_s
      insc_type = s[10, 1].to_s
      raw_insc = s[11, 14].to_s
      insc = (insc_type == "1") ? raw_insc[3..].to_s : raw_insc
      series = s[25, 5].to_s
      number = s[30, 15].to_s
      NfseDpsIdInfo.new(municipality_code:, insc_type:, insc:, series:, number:)
    end

    # Build a 45-char NFS-e Nacional DPS identifier from its fields (nfseDps.R3).
    def build_id(fields)
      raise invalid_build("all DPS identifier fields must be strings") unless fields.is_a?(NfseDpsIdInput)

      mun = Normalise.trim(fields.municipality_code)
      tp = Normalise.trim(fields.insc_type)
      doc = Normalise.trim(fields.insc)&.tr("a-z", "A-Z")
      ser = Normalise.trim(fields.series)
      num = Normalise.trim(fields.number)

      if mun.nil? || tp.nil? || doc.nil? || ser.nil? || num.nil?
        raise invalid_build("all DPS identifier fields must be strings")
      end
      raise invalid_build("invalid municipalityCode") unless mun.match?(SEVEN_DIGITS)

      padded_insc = pad_insc(tp, doc)
      raise invalid_build("invalid series or number") unless ser.match?(SERIES_DIGITS) && num.match?(NUMBER_DIGITS)

      "DPS#{mun}#{tp}#{padded_insc}#{ser.rjust(5, "0")}#{num.rjust(15, "0")}"
    end

    def pad_insc(tp, doc)
      case tp
      when "1"
        raise invalid_build("invalid CPF insc") unless doc.match?(ELEVEN_DIGITS)

        "000#{doc}"
      when "2"
        raise invalid_build("invalid CNPJ insc") unless doc.match?(FOURTEEN_ALNUM)

        doc
      else
        raise invalid_build("invalid inscType")
      end
    end

    def invalid_build(message)
      Error.new(:invalid_input, "nfseDps.buildId", "nfseDps.R3", "nfseDps.buildId: #{message}")
    end

    private_class_method :pad_insc, :invalid_build
    private_constant :SHAPE, :SEVEN_DIGITS, :ELEVEN_DIGITS, :FOURTEEN_ALNUM, :SERIES_DIGITS, :NUMBER_DIGITS
  end
end
