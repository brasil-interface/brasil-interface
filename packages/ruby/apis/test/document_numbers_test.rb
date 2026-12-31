# frozen_string_literal: true

require "test_helper"
require "brasil_interface/apis"

class DocumentNumbersTest < Minitest::Test
  Numbers = BrasilInterface::Apis::DocumentNumbers

  # The mask, spaces around and small letters go (C-NORM).
  def test_reads_a_number
    [
      [:cnpj_of, "12ABC34501DE35", "12.abc.345/01de-35"],
      [:cnpj_of, "11222333000181", " 11.222.333/0001-81\u00a0"],
      [:cpf_of, "11144477735", "111.444.777-35"],
      [:cpf_of, "52998224725", "529.982.247-25"],
      [:nfe_key_of, "35261211222333000181550010000000011000000018", "3526 1211 2223 3300 0181 5500 1000 0000 0110 0000 0018"]
    ].each do |name, good, masked|
      bad = ["", nil, 5, good[1..], "#{good}0", "#{good}\n0", good + " " * 257, good.sub(/\A(...)./, '\1_')]
      bad += good.each_char.with_index.map { |char, i| good.dup.tap { |text| text[i] = (char == "1") ? "2" : "1" } }

      assert_equal [good, good], [Numbers.public_send(name, good), Numbers.public_send(name, masked)]
      assert_empty(bad.select { |value| Numbers.public_send(name, value) })
    end
  end

  # Eleven equal digits are no CPF, though the check digits are right.
  def test_refuses_a_cpf_of_one_digit
    assert_empty(("0".."9").select { |digit| Numbers.cpf_of(digit * 11) })
  end

  # U+017F in capital is S, and would make another text a number (C-NORM).
  def test_folds_only_ascii_letters
    body = "12SBC34501DE"
    2.times { body += Numbers.digit(body, 8).to_s }

    assert_equal body, Numbers.cnpj_of(body.downcase)
    assert_nil Numbers.cnpj_of(body.sub("S", "\u017f"))
    assert_nil Numbers.cpf_of("1234567890\u0669")
  end
end
