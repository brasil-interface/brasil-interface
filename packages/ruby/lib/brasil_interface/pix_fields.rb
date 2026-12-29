# frozen_string_literal: true

module BrasilInterface
  # Internal to the Pix areas, not public (pixFields.ts): the text, amount and field checks that pixCharge, pixPayment
  # and pixAutomatic share.
  module PixFields
    MONEY = /\A(0|[1-9][0-9]{0,9})(?:\.([0-9]{1,2}))?\z/ # pixCharge.R5
    CONTROL = /[\u0000-\u001F\u007F-\u009F]/ # pixCharge.R2

    module_function

    # Text as a JSON string. It has no control character, so only `"` and `\` take a backslash (pixCharge.R3).
    def quote(text)
      '"' + text.gsub(/["\\]/) { |c| "\\#{c}" } + '"'
    end

    # Hundredths with two places, in quotes.
    def money(value)
      whole, places = value.divmod(100)
      format('"%d.%02d"', whole, places)
    end

    # An amount above zero in hundredths (pixCharge.R5), or nil.
    def cents(text)
      match = MONEY.match(text)
      return nil if match.nil?

      value = (match[1] + match[2].to_s.ljust(2, "0")).to_i
      value unless value.zero?
    end

    # Reads the fields of a Pix API request in the order the caller asks, and raises at the first wrong one.
    class Reader
      # `shape` is the rule of a field that is missing or not text. `control` is the rule a control character breaks,
      # when it is not the rule of the field.
      def initialize(fn, shape, klass, fields, control: nil)
        @fn = fn
        @shape = shape
        @control = control
        bad!("fields", shape) unless fields.is_a?(klass)

        @given = fields.to_h.transform_keys { |name| Wire.camel(name) }
      end

      def bad!(name, rule)
        raise Error.bad_argument(@fn, name, "#{@fn.split(".").first}.#{rule}", "bad #{name}")
      end

      # The text of a field, or nil when it is absent.
      def optional(name)
        value = @given[name]
        return nil if value.nil?

        Normalise.text(value) || bad!(name, @shape)
      end

      def required(name)
        optional(name) || bad!(name, @shape)
      end

      # An amount above zero, in hundredths (pixCharge.R5).
      def positive(name, rule, text)
        PixFields.cents(text) || bad!(name, rule)
      end

      # Text as a quoted JSON string, of 1 to `max` characters with no control character.
      def text_field(name, rule, max, text)
        bad!(name, rule) unless text.length.between?(1, max)
        bad!(name, @control || rule) if CONTROL.match?(text)

        PixFields.quote(text)
      end

      # The member `"json":"text",` with its comma, or nothing when the field is absent.
      def member(json, name, rule, max)
        text = optional(name)
        text.nil? ? "" : %("#{json}":#{text_field(name, rule, max, text)},)
      end

      # The `cpf` or `cnpj` member of the payer, without the mask.
      def document(id, rule)
        return %("cpf":"#{Cpf.parse(id)}") if Cpf.valid?(id)
        return %("cnpj":"#{Cnpj.parse(id)}") if Cnpj.valid?(id)

        bad!("payerTaxId", rule)
      end

      # The text when it is one of `codes`, or raises `rule`.
      def choice(name, rule, codes, text)
        codes.include?(text) ? text : bad!(name, rule)
      end
    end
  end
end
