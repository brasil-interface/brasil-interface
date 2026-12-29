# frozen_string_literal: true

require "test_helper"
require "json"

class PixAutomaticTest < Minitest::Test
  PIX = BrasilInterface::PixAutomatic
  ID = "RR1234567820240115abcdefghijk"

  def test_a_recurrence_is_json_that_reads_back
    body = PIX.build_recurrence(PIX::RecurrenceInput.new(contract: "63100862", payer_tax_id: "123.456.789-09",
      payer_name: "Fulano de Tal", start_date: "2024-04-01", frequency: "MENSAL", retry_policy: "NAO_PERMITE",
      minimum_amount: "50"))

    assert_equal({"vinculo" => {"contrato" => "63100862", "devedor" => {"cpf" => "12345678909", "nome" => "Fulano de Tal"}},
                  "calendario" => {"dataInicial" => "2024-04-01", "periodicidade" => "MENSAL"},
                  "valor" => {"valorMinimoRecebedor" => "50.00"}, "politicaRetentativa" => "NAO_PERMITE"},
      JSON.parse(body))
  end

  def test_the_id_of_a_recurrence_is_trimmed_in_a_charge
    body = PIX.build_charge(PIX::RecurringChargeInput.new(recurrence_id: " #{ID} ", amount: "106.07",
      due_date: "2024-04-15", account: "012682", account_type: "CORRENTE"))

    assert_equal({"idRec" => ID, "ajusteDiaUtil" => true}, JSON.parse(body).slice("idRec", "ajusteDiaUtil"))
    assert_equal "2024-01-15", PIX.get_recurrence_info(" #{ID} ").created_on
  end

  def test_a_field_that_is_not_valid_utf8_is_not_text
    assert_error(:invalid_argument, "pixAutomatic.buildRecurrence", "pixAutomatic.R3", field: "payerName") do
      PIX.build_recurrence(PIX::RecurrenceInput.new(contract: "63100862", payer_tax_id: "12345678909",
        payer_name: "\xff", start_date: "2024-04-01", frequency: "MENSAL", retry_policy: "NAO_PERMITE"))
    end
  end

  def test_a_rejection_says_why
    body = JSON.generate({"recs" => [{"idRec" => ID, "status" => "REJEITADA",
                                      "encerramento" => {"rejeicao" => {"codigo" => "AP13", "descricao" => "Rejeitada pelo pagador"}}}]})

    assert_equal [BrasilInterface::PixAutomatic::RecurrenceNotice.new(recurrence_id: ID, status: "REJEITADA",
      reason_code: "AP13", reason: "Rejeitada pelo pagador")], PIX.get_recurrences(body)
  end
end
