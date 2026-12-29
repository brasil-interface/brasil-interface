defmodule BrasilInterface.PixChargeTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.PixCharge
  alias BrasilInterface.PixCharge.DueChargeInput
  alias BrasilInterface.PixCharge.ImmediateChargeInput

  @charge %DueChargeInput{
    receiver: "cobranca@example.com",
    amount: "37.00",
    due_date: "2026-07-31",
    payer_tax_id: "11222333000181",
    payer_name: "Empresa de Alimentos SA"
  }

  test "an immediate charge is JSON that reads back" do
    payer_name = "Ana \"Naná\" \\ Souza"

    fields = %ImmediateChargeInput{
      receiver: "cobranca@example.com",
      amount: "37.00",
      payer_tax_id: "11222333000181",
      payer_name: payer_name
    }

    assert {:ok, body} = PixCharge.build_immediate(fields)

    assert JSON.decode!(body) == %{
             "calendario" => %{"expiracao" => 86_400},
             "devedor" => %{"cnpj" => "11222333000181", "nome" => payer_name},
             "valor" => %{"original" => "37.00"},
             "chave" => "cobranca@example.com"
           }
  end

  test "a charge with a due date is JSON that reads back" do
    fields = %{
      @charge
      | fine_type: "2",
        fine_value: "2",
        interest_type: "3",
        interest_value: "1",
        discount_type: "1",
        discount_value: "5.5",
        discount_date: "2026-07-20"
    }

    assert {:ok, body} = PixCharge.build_due(fields)

    assert JSON.decode!(body)["valor"] == %{
             "original" => "37.00",
             "multa" => %{"modalidade" => 2, "valorPerc" => "2.00"},
             "juros" => %{"modalidade" => 3, "valorPerc" => "1.00"},
             "desconto" => %{
               "modalidade" => 1,
               "descontoDataFixa" => [%{"data" => "2026-07-20", "valorPerc" => "5.50"}]
             }
           }
  end

  test "an error names the field and the rule" do
    assert {:error,
            %Error{
              kind: :invalid_argument,
              function: "pixCharge.buildDue",
              field: "discountDate",
              rule: "pixCharge.R15"
            }} = PixCharge.build_due(%{@charge | discount_date: "2026-07-20"})
  end

  test "the closed days are not changed" do
    closed = ["2026-08-03", "2026-07-31"]
    assert PixCharge.get_last_payment_date("2026-07-31", 0, closed) == {:ok, "2026-08-04"}
    assert closed == ["2026-08-03", "2026-07-31"]
  end

  test "build_immediate! returns the body, and raises the error" do
    assert PixCharge.build_immediate!(%ImmediateChargeInput{
             receiver: "cobranca@example.com",
             amount: "37"
           }) ==
             ~s({"calendario":{"expiracao":86400},"valor":{"original":"37.00"},"chave":"cobranca@example.com"})

    error = assert_raise Error, fn -> PixCharge.build_immediate!(%ImmediateChargeInput{}) end
    assert error.rule == "pixCharge.R3"
  end

  test "build_due! returns the body, and raises the error" do
    assert PixCharge.build_due!(@charge) =~ ~s("dataDeVencimento":"2026-07-31")

    error = assert_raise Error, fn -> PixCharge.build_due!(%{@charge | amount: "0"}) end
    assert error.rule == "pixCharge.R5"
  end

  test "get_last_payment_date! returns the day, and raises the error" do
    assert PixCharge.get_last_payment_date!("2020-12-25", 4, []) == "2021-01-04"

    error = assert_raise Error, fn -> PixCharge.get_last_payment_date!("x", 0, []) end
    assert error.rule == "pixCharge.R18"
  end

  test "a field that is not valid UTF-8 is not text" do
    fields = %ImmediateChargeInput{
      receiver: "cobranca@example.com",
      amount: "37.00",
      payer_tax_id: "11222333000181",
      payer_name: <<0xFF>>
    }

    assert {:error, %Error{kind: :invalid_argument, rule: "pixCharge.R3", field: "payerName"}} =
             PixCharge.build_immediate(fields)
  end
end
