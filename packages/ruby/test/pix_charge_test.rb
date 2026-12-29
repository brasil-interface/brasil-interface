# frozen_string_literal: true

require "test_helper"
require "json"

class PixChargeTest < Minitest::Test
  PIX = BrasilInterface::PixCharge
  IMMEDIATE = BrasilInterface::PixCharge::ImmediateChargeInput
  DUE = BrasilInterface::PixCharge::DueChargeInput
  FIELDS = {receiver: "cobranca@example.com", amount: "37.00", due_date: "2026-07-31", payer_tax_id: "11222333000181",
            payer_name: "Empresa de Alimentos SA"}

  def test_an_immediate_charge_is_json_that_reads_back
    payer_name = 'Ana "Naná" \\ Souza'
    body = PIX.build_immediate(IMMEDIATE.new(receiver: "cobranca@example.com", amount: "37.00",
      payer_tax_id: "11222333000181", payer_name:))

    assert_equal({"calendario" => {"expiracao" => 86_400}, "devedor" => {"cnpj" => "11222333000181", "nome" => payer_name},
                  "valor" => {"original" => "37.00"}, "chave" => "cobranca@example.com"}, JSON.parse(body))
  end

  def test_a_charge_with_a_due_date_is_json_that_reads_back
    body = PIX.build_due(DUE.new(**FIELDS, fine_type: "2", fine_value: "2", interest_type: "3", interest_value: "1",
      discount_type: "1", discount_value: "5.5", discount_date: "2026-07-20"))

    assert_equal({"original" => "37.00", "multa" => {"modalidade" => 2, "valorPerc" => "2.00"},
                  "juros" => {"modalidade" => 3, "valorPerc" => "1.00"},
                  "desconto" => {"modalidade" => 1, "descontoDataFixa" => [{"data" => "2026-07-20", "valorPerc" => "5.50"}]}},
      JSON.parse(body)["valor"])
  end

  def test_a_field_that_is_not_valid_utf8_is_not_text
    assert_error(:invalid_argument, "pixCharge.buildImmediate", "pixCharge.R3", field: "message") do
      PIX.build_immediate(IMMEDIATE.new(receiver: "cobranca@example.com", amount: "37.00", message: "\xff"))
    end
  end

  def test_an_error_names_the_field_and_the_rule
    assert_error(:invalid_argument, "pixCharge.buildDue", "pixCharge.R15", field: "discountDate") do
      PIX.build_due(DUE.new(**FIELDS, discount_date: "2026-07-20"))
    end
  end

  def test_the_closed_days_are_not_changed
    closed = ["2026-08-03", "2026-07-31"].freeze

    assert_equal "2026-08-04", PIX.get_last_payment_date("2026-07-31", 0, closed)
  end
end
