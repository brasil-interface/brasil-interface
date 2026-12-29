defmodule BrasilInterface.PixAutomaticTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.PixAutomatic
  alias BrasilInterface.PixAutomatic.ConfirmationInput
  alias BrasilInterface.PixAutomatic.RecurrenceInput
  alias BrasilInterface.PixAutomatic.RecurringChargeInput

  @id "RR1234567820240115abcdefghijk"

  @recurrence %RecurrenceInput{
    contract: "63100862",
    payer_tax_id: "123.456.789-09",
    payer_name: "Fulano de Tal",
    start_date: "2024-04-01",
    frequency: "MENSAL",
    retry_policy: "NAO_PERMITE",
    minimum_amount: "50"
  }

  @charge %RecurringChargeInput{
    recurrence_id: @id,
    amount: "106.07",
    due_date: "2024-04-15",
    account: "012682",
    account_type: "CORRENTE"
  }

  @confirmation %ConfirmationInput{
    recurrence_id: @id,
    expires_at: "2023-12-20T12:17:11.926Z",
    payer_tax_id: "12345678909",
    ispb: "91193552",
    account: "550689",
    branch: "2569"
  }

  test "a recurrence is JSON that reads back" do
    assert {:ok, body} = PixAutomatic.build_recurrence(@recurrence)

    assert JSON.decode!(body) == %{
             "vinculo" => %{
               "contrato" => "63100862",
               "devedor" => %{"cpf" => "12345678909", "nome" => "Fulano de Tal"}
             },
             "calendario" => %{"dataInicial" => "2024-04-01", "periodicidade" => "MENSAL"},
             "valor" => %{"valorMinimoRecebedor" => "50.00"},
             "politicaRetentativa" => "NAO_PERMITE"
           }
  end

  test "the id of a recurrence is trimmed in a charge" do
    fields = %{@charge | recurrence_id: " #{@id} "}

    assert {:ok, body} = PixAutomatic.build_charge(fields)
    assert %{"idRec" => @id, "ajusteDiaUtil" => true} = JSON.decode!(body)
    assert {:ok, %{created_on: "2024-01-15"}} = PixAutomatic.get_recurrence_info(" #{@id} ")
  end

  test "a rejection says why" do
    encerramento = %{"rejeicao" => %{"codigo" => "AP13", "descricao" => "Rejeitada pelo pagador"}}

    body =
      JSON.encode!(%{
        "recs" => [%{"idRec" => @id, "status" => "REJEITADA", "encerramento" => encerramento}]
      })

    assert PixAutomatic.get_recurrences(body) ==
             {:ok,
              [
                %{
                  recurrence_id: @id,
                  status: "REJEITADA",
                  reason_code: "AP13",
                  reason: "Rejeitada pelo pagador"
                }
              ]}
  end

  test "get_recurrence_info! returns the info, and raises the error" do
    assert %{allows_retry: true, ispb: "12345678"} = PixAutomatic.get_recurrence_info!(@id)

    error = assert_raise Error, fn -> PixAutomatic.get_recurrence_info!("RX") end
    assert error.rule == "pixAutomatic.R1"
  end

  test "build_recurrence! returns the body, and raises the error" do
    assert PixAutomatic.build_recurrence!(@recurrence) =~ ~s("politicaRetentativa":"NAO_PERMITE")

    error = assert_raise Error, fn -> PixAutomatic.build_recurrence!(%RecurrenceInput{}) end
    assert error.rule == "pixAutomatic.R3"
  end

  test "build_confirmation! returns the body, and raises the error" do
    assert PixAutomatic.build_confirmation!(@confirmation) =~ ~s("cpf":"12345678909")

    error = assert_raise Error, fn -> PixAutomatic.build_confirmation!(%ConfirmationInput{}) end
    assert error.rule == "pixAutomatic.R3"
  end

  test "build_charge! returns the body, and raises the error" do
    assert PixAutomatic.build_charge!(@charge) =~ ~s("valor":{"original":"106.07"})

    error = assert_raise Error, fn -> PixAutomatic.build_charge!(%RecurringChargeInput{}) end
    assert error.rule == "pixAutomatic.R3"
  end

  test "get_recurrences! returns the notices, and raises the error" do
    body = JSON.encode!(%{"recs" => [%{"idRec" => @id, "status" => "APROVADA"}]})

    assert [%{status: "APROVADA", reason: nil}] = PixAutomatic.get_recurrences!(body)

    error = assert_raise Error, fn -> PixAutomatic.get_recurrences!("{}") end
    assert error.rule == "pixAutomatic.R15"
  end

  test "get_charges! returns the notices, and raises the error" do
    body = JSON.encode!(%{"cobsr" => [%{"idRec" => @id, "txid" => "x", "status" => "ATIVA"}]})

    assert [%{txid: "x", amount: nil}] = PixAutomatic.get_charges!(body)

    error = assert_raise Error, fn -> PixAutomatic.get_charges!("{}") end
    assert error.rule == "pixAutomatic.R16"
  end

  test "a field that is not valid UTF-8 is not text, and a body that is not UTF-8 is not JSON" do
    assert {:error, %Error{kind: :invalid_argument, rule: "pixAutomatic.R3", field: "message"}} =
             PixAutomatic.build_charge(%{@charge | message: <<0xFF>>})

    assert {:error, %Error{kind: :invalid_input, rule: "pixAutomatic.R14"}} =
             PixAutomatic.get_recurrences(<<"{\"recs\":[]}", 0xFF>>)
  end
end
