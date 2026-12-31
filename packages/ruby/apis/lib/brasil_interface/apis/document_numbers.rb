# frozen_string_literal: true

module BrasilInterface
  module Apis
    # CNPJ, CPF and NF-e key checks (cnpj.R7, cpf, nfeKey). This gem does not load the core.
    module DocumentNumbers
      CNPJ = /\A[0-9A-Z]{12}[0-9]{2}\z/
      CPF = /\A(?!([0-9])\1{10})[0-9]{11}\z/
      NFE_KEY = /\A[0-9]{6}[0-9A-Z]{12}[0-9]{26}\z/

      module_function

      # The 14 characters of a valid CNPJ, letters included, else nil.
      def cnpj_of(value)
        checked(value, " ./-", CNPJ, 2, 8)
      end

      # The 11 digits of a valid CPF, else nil.
      def cpf_of(value)
        checked(value, " .-", CPF, 2, 10)
      end

      # The 44 characters of a valid NF-e key, of any model, else nil.
      def nfe_key_of(value)
        checked(value, " ", NFE_KEY, 1, 8)
      end

      # The value without its mask, in capital letters, when it has the shape and its last `digits` characters are check digits.
      def checked(value, mask, shape, digits, cycle)
        return nil unless Text.within_cap?(value)

        text = Text.trimmed(value).delete(mask).upcase(:ascii)
        text if shape.match?(text) && (1..digits).all? { |left| text[-left].to_i == digit(text[0...-left].to_s, cycle) }
      end

      # The mod-11 digit. Weights start at 2 on the right, and again after `cycle`.
      def digit(body, cycle)
        total = body.reverse.each_byte.with_index.sum { |byte, i| (byte - 48) * (i % cycle + 2) }
        # 11 and 10 are written 0.
        (11 - total % 11) % 11 % 10
      end
    end
  end
end
