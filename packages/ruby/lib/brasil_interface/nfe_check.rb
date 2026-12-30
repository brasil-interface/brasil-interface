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

    # Check NCM, CFOP, CST/CSOSN, and item total (quantity * unit_price_cents == item_total_cents) of one NF-e item (nfeCheck.R4).
    def check_item(ncm_code, cfop_code, tax_situation, quantity, unit_price_cents, item_total_cents)
      issues = [] #: Array[String]
      issues << "invalid_ncm" unless Ncm.valid?(ncm_code)
      issues << "invalid_cfop" unless Cfop.valid?(cfop_code)
      issues << "invalid_tax_situation" unless Cst.valid?(tax_situation) || Csosn.valid?(tax_situation)

      amounts_ok = non_negative_int?(quantity) &&
        non_negative_int?(unit_price_cents) &&
        non_negative_int?(item_total_cents)
      if !amounts_ok
        issues << "negative_amount"
      elsif quantity * unit_price_cents != item_total_cents
        issues << "item_total_mismatch"
      end

      issues
    end

    def non_negative_int?(value)
      value.is_a?(Integer) && value >= 0
    end

    private_class_method :non_negative_int?
  end
end
