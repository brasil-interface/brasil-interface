# frozen_string_literal: true

require "test_helper"
require "json"

class PixPaymentTest < Minitest::Test
  PIX = BrasilInterface::PixPayment
  REFUND = BrasilInterface::PixPayment::RefundInput
  PAYMENT = {"endToEndId" => "E12345678202009091221abcdef12345", "valor" => "110.00",
             "horario" => "2020-09-09T20:15:00.358Z"}.freeze

  def test_a_refund_is_json_that_reads_back
    description = 'Troco "devolvido" \\'
    body = PIX.build_refund(REFUND.new(amount: "7.9", description:))

    assert_equal({"valor" => "7.90", "descricao" => description}, JSON.parse(body))
  end

  def test_a_payment_and_its_refunds_come_from_the_same_body
    refund = {"id" => "1", "rtrId" => "D12345678202009091221abcdf098765", "valor" => "10.00",
              "horario" => {"solicitacao" => PAYMENT["horario"]}, "status" => "EM_PROCESSAMENTO"}
    body = JSON.generate({"pix" => [PAYMENT, PAYMENT.merge("devolucoes" => [refund])]})

    assert_equal 2, PIX.get_payments(body).length
    refunds = PIX.get_refunds(body)

    assert_equal ["1", "ORIGINAL", nil], [refunds.first.refund_id, refunds.first.nature, refunds.first.settled_at]
    assert_equal PAYMENT["endToEndId"], refunds.first.end_to_end_id
  end

  def test_the_body_of_a_charge_that_was_built_is_not_a_notification
    input = BrasilInterface::PixCharge::ImmediateChargeInput.new(receiver: "cobranca@example.com", amount: "1.00")
    charge = BrasilInterface::PixCharge.build_immediate(input)

    assert_error(:invalid_input, "pixPayment.getPayments", "pixPayment.R6") { PIX.get_payments(charge) }
  end

  def test_a_description_that_is_not_valid_utf8_is_not_text
    assert_error(:invalid_argument, "pixPayment.buildRefund", "pixPayment.R1", field: "description") do
      PIX.build_refund(REFUND.new(amount: "1.00", description: "\xff"))
    end
  end
end
