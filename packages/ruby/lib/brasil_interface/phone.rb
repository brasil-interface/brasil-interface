# frozen_string_literal: true

require "securerandom"

module BrasilInterface
  # Phone: Brazilian phone number under the Anatel plan, DDD and subscriber (phone.R1 to phone.R19).
  module Phone
    # Separators (C-NORM-3): hyphen, parentheses and space. `+` is never a separator (phone.R2).
    SHAPE = Normalise::Shape.new(rule: "phone.R1", separators: "-() ", pattern: /\A[0-9]{10,11}\z/, upper: false,
      steps: Normalise::Steps.new(symbol: "phone.R2", alphabet: "phone.R1", length: "phone.R1", chars: /[0-9]/))
    DDDS = Tables::PHONE_AREA_CODES.keys.freeze
    FIXED_MASK = "dd dddd-dddd"
    MOBILE_MASK = "dd ddddd-dddd"
    SERVICE = /\A(?:300|303|500|800|900)[0-9]{7}\z/ # CNG service numbers (phone.R15)

    module_function

    # Return whether `value` is a valid phone number: a DDD from the table and a valid subscriber (phone.R1 to R6, R8).
    # `as_of` is an ISO date: only the prefixes that hold on that day count (phone.R19). Without it, a number counts if
    # it is valid before or after 1 March 2027 (phone.R17). Never raises because of the value.
    def valid?(value, as_of: nil)
      !valid_kind("phone.isValid", value, as_of).nil?
    end

    # Return whether `value` is a valid fixed (landline) number (phone.R13), on `as_of` when given.
    def valid_landline?(value, as_of: nil)
      valid_kind("phone.isValidLandline", value, as_of) == "landline"
    end

    # Return whether `value` is a valid mobile number (phone.R14), on `as_of` when given.
    def valid_mobile?(value, as_of: nil)
      valid_kind("phone.isValidMobile", value, as_of) == "mobile"
    end

    # Return whether `value` is a CNG service number: 10 digits in series 300, 303, 500, 800 or 900 (phone.R15, R16).
    # No DDD check, and a 3-digit utility code is not accepted.
    def valid_service?(value)
      s = Normalise.canonical(value, SHAPE)
      !s.nil? && SERVICE.match?(s)
    end

    # Return `DD NNNN-NNNN` (fixed) or `DD NNNNN-NNNN` (9 digits). Checks the shape and the subscriber rule, not the DDD (phone.R10).
    def format(value)
      s = checked!("phone.format", value)
      Digits.mask((s.length == 11) ? MOBILE_MASK : FIXED_MASK, s)
    end

    # Return the canonical form (digits only, DDD and subscriber) of a value that passes the checks of `format`, no DDD check (phone.R11).
    def parse(value)
      checked!("phone.parse", value)
    end

    # Return a mobile number: a random DDD from the table and a subscriber starting with 9. Test data only.
    def generate(formatted: false)
      Options.check_bool("phone.generate", "formatted", formatted)
      s = "#{DDDS[SecureRandom.random_number(DDDS.length)]}9#{Digits.random_chars(8, Digits::DIGITS)}"
      formatted ? Digits.mask(MOBILE_MASK, s) : s
    end

    # Remove a leading `+55` and the blanks after it (phone.R9). Any other value comes back trimmed and unchanged.
    # Raises invalid_input for an empty value, or one with nothing left after `+55`.
    def remove_international_dialing_code(value)
      t = Normalise.bounded(value).to_s
      rest = t.start_with?("+55") ? Normalise.trim(t[3..]).to_s : t
      raise Error.new(:invalid_input, "phone.removeInternationalDialingCode", "phone.R9", "phone.removeInternationalDialingCode: value is empty or nothing is left after +55") if rest.empty?

      rest
    end

    # The kind of subscriber of a valid number, else nil. `as_of` is checked first (phone.R19).
    def valid_kind(fn, value, as_of)
      raise Error.bad_argument(fn, "asOf", "C-OPT-2", "asOf is not an ISO date") if !as_of.nil? && IsoDate.parse_day(as_of).nil?

      s = Normalise.canonical(value, SHAPE)
      kind_of_subscriber(s, as_of) if !s.nil? && DDDS.include?(s[0, 2])
    end

    # The canonical form after the shape (phone.R1, R2) and subscriber (phone.R4, R5, R18) checks.
    def checked!(fn, value)
      s = Normalise.canonical!(fn, value, SHAPE)
      raise Error.new(:invalid_input, fn, (s.length == 11) ? "phone.R4" : "phone.R5", "#{fn}: subscriber shape is wrong") if kind_of_subscriber(s).nil?

      s
    end

    # The kind of subscriber of a canonical number, or nil when no prefix fits (phone.R4, R5, R18). Only the prefixes that
    # hold on `date` count, or every prefix without one (phone.R17).
    def kind_of_subscriber(s, date = nil)
      row = Tables::PHONE_SUBSCRIBERS.find do |kind, prefix, from, till|
        (kind == "landline") == (s.length == 10) && s[2..].to_s.start_with?(prefix.to_s) &&
          (date.nil? || ((from || date) <= date && date <= (till || date)))
      end
      row&.first
    end

    private_class_method :valid_kind, :checked!, :kind_of_subscriber
    private_constant :SHAPE, :DDDS, :FIXED_MASK, :MOBILE_MASK, :SERVICE
  end
end
