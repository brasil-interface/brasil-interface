# frozen_string_literal: true

require "test_helper"

class NfeRejectionTest < Minitest::Test
  NFE_REJECTION = BrasilInterface::NfeRejection

  def test_accepts_three_or_four_digits_with_spaces_at_any_place_and_at_the_ends
    ["100", "204", "301", "1000", "1368", " 204 ", "2 04", "1 000"].each { |v| assert NFE_REJECTION.valid?(v) }
  end

  def test_rejects_an_unknown_code_a_wrong_length_a_letter_and_fullwidth_digits
    ["000", "20", "2040", "20400", "20A", "", "２０４"].each { |v| refute NFE_REJECTION.valid?(v) }
  end

  def test_a_value_that_is_not_a_string_or_is_over_256_characters_is_false
    refute NFE_REJECTION.valid?(nil)
    refute NFE_REJECTION.valid?("2" * 257)
  end

  def test_get_returns_the_record_of_a_code
    assert_equal({code: "100", category: "processing", message: "Autorizado o uso da NF-e", fix: nil},
      NFE_REJECTION.get("100").to_h)
    assert_equal(
      {
        code: "204",
        category: "rejected",
        message: "Rejeição: Duplicidade de NF-e [nRec:999999999999999]",
        fix: "Consulte a chave de acesso na SEFAZ; esta numeração e série já foi autorizada anteriormente."
      },
      NFE_REJECTION.get(" 204 ").to_h
    )
    assert_equal(
      {
        code: "301",
        category: "denied",
        message: "Uso Denegado: Irregularidade fiscal do emitente",
        fix: "Regularize a situação cadastral do emitente junto à SEFAZ da UF antes de emitir novas notas."
      },
      NFE_REJECTION.get("301").to_h
    )
  end

  def test_get_returns_the_record_of_a_four_digit_code
    assert_equal(
      {
        code: "1000",
        category: "rejected",
        message: "Município do fato gerador do IBS informado indevidamente",
        fix: nil
      },
      NFE_REJECTION.get("1000").to_h
    )
    assert_equal(
      {
        code: "1368",
        category: "rejected",
        message: "Código de Crédito Presumido (cCredPres) da Operação não permitido [nItem: 999]",
        fix: nil
      },
      NFE_REJECTION.get("1368").to_h
    )
  end

  def test_get_returns_nil_for_an_unknown_code
    assert_nil NFE_REJECTION.get("000")
    assert_nil NFE_REJECTION.get("")
    assert_nil NFE_REJECTION.get(nil)
  end
end
