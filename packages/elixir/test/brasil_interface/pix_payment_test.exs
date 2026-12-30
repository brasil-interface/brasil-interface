defmodule BrasilInterface.PixPaymentTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Error
  alias BrasilInterface.PixCharge
  alias BrasilInterface.PixCharge.ImmediateChargeInput
  alias BrasilInterface.PixPayment
  alias BrasilInterface.PixPayment.RefundInput

  @pix %{
    "endToEndId" => "E12345678202009091221abcdef12345",
    "valor" => "110.00",
    "horario" => "2020-09-09T20:15:00.358Z"
  }

  test "a refund is JSON that reads back" do
    description = ~s(Troco "devolvido" \\)
    fields = %RefundInput{amount: "7.9", description: description}

    assert {:ok, body} = PixPayment.build_refund(fields)
    assert JSON.decode!(body) == %{"valor" => "7.90", "descricao" => description}
  end

  test "a payment and its refunds come from the same body" do
    refund = %{
      "id" => "1",
      "rtrId" => "D12345678202009091221abcdf098765",
      "valor" => "10.00",
      "horario" => %{"solicitacao" => @pix["horario"]},
      "status" => "EM_PROCESSAMENTO"
    }

    body = JSON.encode!(%{"pix" => [@pix, Map.put(@pix, "devolucoes", [refund])]})

    assert {:ok, payments} = PixPayment.get_payments(body)
    assert length(payments) == 2

    assert {:ok, [info]} = PixPayment.get_refunds(body)
    assert %{refund_id: "1", nature: "ORIGINAL", settled_at: nil} = info
    assert info.end_to_end_id == @pix["endToEndId"]
  end

  test "the body of a charge that was built is not a notification" do
    body =
      PixCharge.build_immediate!(%ImmediateChargeInput{
        receiver: "cobranca@example.com",
        amount: "1.00"
      })

    assert {:error, %Error{kind: :invalid_input, rule: "pixPayment.R6"}} =
             PixPayment.get_payments(body)
  end

  test "build_refund! returns the body, and raises the error" do
    assert PixPayment.build_refund!(%RefundInput{amount: "7"}) == ~s({"valor":"7.00"})

    error = assert_raise Error, fn -> PixPayment.build_refund!(%RefundInput{}) end
    assert error.rule == "pixPayment.R1"
  end

  test "get_payments! returns the payments, and raises the error" do
    body = JSON.encode!(%{"pix" => [@pix]})
    assert [%{amount: "110.00"}] = PixPayment.get_payments!(body)

    error = assert_raise Error, fn -> PixPayment.get_payments!("[]") end
    assert error.rule == "pixPayment.R5"
  end

  test "get_refunds! returns the refunds, and raises the error" do
    body = JSON.encode!(%{"pix" => [@pix]})
    assert [] = PixPayment.get_refunds!(body)

    error = assert_raise Error, fn -> PixPayment.get_refunds!("{}") end
    assert error.rule == "pixPayment.R7"
  end

  test "get_charges! returns the charges, and raises the error" do
    body =
      JSON.encode!(%{
        "cobs" => [%{"txid" => "7978c0c97ea847e78e8849634473c1f1", "status" => "ATIVA"}]
      })

    assert [%{type: "immediate", status: "ATIVA"}] = PixPayment.get_charges!(body)

    error = assert_raise Error, fn -> PixPayment.get_charges!("{}") end
    assert error.rule == "pixPayment.R8"
  end

  test "a body has up to 1,000,000 characters, counted as code points" do
    start = ~s({"pix":[],"x":")
    body = start <> String.duplicate("😀", 1_000_000 - String.length(start) - 2) <> ~s("})

    assert PixPayment.get_payments(body) == {:ok, []}

    assert {:error, %Error{kind: :invalid_input, rule: "pixPayment.R5"}} =
             PixPayment.get_payments(body <> " ")
  end

  test "a field that is not valid UTF-8 is not text, and a body that is not UTF-8 is not JSON" do
    assert {:error, %Error{kind: :invalid_argument, rule: "pixPayment.R1", field: "amount"}} =
             PixPayment.build_refund(%RefundInput{amount: <<0xFF>>})

    assert {:error, %Error{kind: :invalid_input, rule: "pixPayment.R5"}} =
             PixPayment.get_payments(<<"{\"pix\":[]}", 0xFF>>)
  end
end
