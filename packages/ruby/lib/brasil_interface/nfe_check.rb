# frozen_string_literal: true

module BrasilInterface
  # Pre-send NF-e field checker over already-read fields (nfeCheck.R1 to nfeCheck.R4, DEC-451).
  module NfeCheck
    module_function

    # Compute the expected NF-e total (vNF, MOC 7.0 Anexo I W16-10) in cents (nfeCheck.R1, nfeCheck.R2).
    def expected_total(products_total_cents, discount_cents, icms_deson_cents, additions_cents)
      unless non_negative_int?(products_total_cents) &&
          non_negative_int?(discount_cents) &&
          non_negative_int?(icms_deson_cents) &&
          non_negative_int?(additions_cents)
        raise Error.new(
          :invalid_input,
          "nfeCheck.expectedTotal",
          "nfeCheck.R1",
          "nfeCheck.expectedTotal: all monetary amounts must be non-negative integers in cents"
        )
      end

      products_total_cents - discount_cents - icms_deson_cents + additions_cents
    end

    # Check access key, issuer/recipient documents, and MOC 7.0 W16-10 total over already-read NF-e fields (nfeCheck.R3).
    def check(
      access_key,
      issuer_cnpj,
      recipient_document,
      products_total_cents,
      discount_cents,
      icms_deson_cents,
      additions_cents,
      invoice_total_cents
    )
      issues = [] #: Array[String]
      key_valid = NfeKey.valid?(access_key)
      issues << "invalid_access_key" unless key_valid

      issuer_valid = Cnpj.valid?(issuer_cnpj)
      issues << "invalid_issuer_cnpj" unless issuer_valid

      if key_valid && issuer_valid
        key_issuer = NfeKey.get_info(access_key).issuer
        canonical_issuer = Cnpj.parse(issuer_cnpj)
        issues << "issuer_key_mismatch" unless key_issuer == canonical_issuer
      end

      trimmed_recipient = Normalise.trim(recipient_document)
      if !trimmed_recipient.nil? && !trimmed_recipient.empty? &&
          !Cpf.valid?(recipient_document) && !Cnpj.valid?(recipient_document)
        issues << "invalid_recipient_document"
      end

      amounts_ok = non_negative_int?(products_total_cents) &&
        non_negative_int?(discount_cents) &&
        non_negative_int?(icms_deson_cents) &&
        non_negative_int?(additions_cents) &&
        non_negative_int?(invoice_total_cents)
      if !amounts_ok
        issues << "negative_amount"
      else
        expected = products_total_cents - discount_cents - icms_deson_cents + additions_cents
        issues << "total_mismatch" unless invoice_total_cents == expected
      end

      issues
    end

    ITEM_SCALE = 1_000_000_000_000 # 10^12 (10^4 * 10^10 / 10^2)
    DECIMAL_FORM = /\A([0-9]+)(?:\.([0-9]+))?\z/
    private_constant :ITEM_SCALE, :DECIMAL_FORM

    # Check NCM, CFOP, CST/CSOSN, and item total (qCom * vUnCom vs vProd with R$ 0.01 tolerance per MOC 7.0 I11-10) of one NF-e item (nfeCheck.R4).
    def check_item(ncm_code, cfop_code, tax_situation, quantity, unit_price, item_total_cents)
      issues = [] #: Array[String]
      issues << "invalid_ncm" unless Ncm.valid?(ncm_code)
      issues << "invalid_cfop" unless Cfop.valid?(cfop_code)
      issues << "invalid_tax_situation" unless Cst.valid?(tax_situation) || Csosn.valid?(tax_situation)

      q_scaled = parse_decimal_scaled(quantity, 11, 4)
      u_scaled = parse_decimal_scaled(unit_price, 11, 10)
      if q_scaled.nil? || u_scaled.nil? || !non_negative_int?(item_total_cents)
        issues << "negative_amount"
      else
        expected_cents = round_half_even_div(q_scaled * u_scaled, ITEM_SCALE)
        diff = expected_cents - item_total_cents
        issues << "item_total_mismatch" if diff > 1 || diff < -1
      end

      issues
    end

    def non_negative_int?(value)
      value.is_a?(Integer) && value >= 0
    end

    def parse_decimal_scaled(value, max_int, max_frac)
      s = Normalise.trim(value)
      return nil if s.nil?

      match = DECIMAL_FORM.match(s)
      return nil if match.nil?

      int_part = match[1]
      frac_part = match[2] || ""
      return nil if int_part.nil? || int_part.length > max_int || frac_part.length > max_frac

      (int_part + frac_part.ljust(max_frac, "0")).to_i(10)
    end

    def round_half_even_div(numerator, denom)
      q, r = numerator.divmod(denom)
      twice = r * 2
      q += 1 if twice > denom || (twice == denom && q.odd?)
      q
    end

    private_class_method :non_negative_int?, :parse_decimal_scaled, :round_half_even_div
  end
end
