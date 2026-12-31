# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoiceArgumentsTest do
  # The arguments that the shared cases cannot give.
  use ExUnit.Case, async: true

  import BrasilInterface.Apis.ReceivedInvoiceServer

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.ReceivedInvoice

  @tax_id %{"kind" => "invalid_input", "rule" => "receivedInvoice.R3", "field" => "taxId"}
  @empty %{"text" => "empty"}

  test "another request, or none, is a bad argument" do
    wanted = %{"kind" => "invalid_argument", "rule" => "receivedInvoice.R3", "field" => "request"}

    for {fun, other} <- [
          {"listSince", "getByNsu"},
          {"getByNsu", "getByKey"},
          {"getByKey", "listSince"}
        ],
        request <- [request(other, %{}), %{}, nil] do
      assert_error(call(fun, request, []), wanted)
    end

    # The options may be left out.
    for call <- [
          &ReceivedInvoice.list_since/1,
          &ReceivedInvoice.get_by_nsu/1,
          &ReceivedInvoice.get_by_key/1
        ],
        do: assert_error(call.(nil), wanted)

    assert {:error, %Error{rule: "C-OPT-1", field: "options"}} =
             ReceivedInvoice.list_since(nil, :none)

    port = serve_reply(@empty)

    after_nsu = %{
      "kind" => "invalid_argument",
      "rule" => "receivedInvoice.R3",
      "field" => "afterNsu"
    }

    assert_error(list(port, %{"afterNsu" => false}), after_nsu)
  end

  describe "the numbers" do
    test "a value of over 256 characters is refused" do
      port = serve_reply(@empty)
      tax_id = "12ABC34501DE35"
      assert {:ok, _page} = list(port, %{"taxId" => String.pad_trailing(tax_id, 256)})
      assert_error(list(port, %{"taxId" => String.pad_trailing(tax_id, 257)}), @tax_id)
    end

    test "only ASCII letters are letters" do
      # U+0131 is `I` in capitals, and 12ABC3450IDE has a valid pair of digits.
      for digits <- 0..99 do
        tax_id = "12ABC3450\u0131DE" <> String.pad_leading("#{digits}", 2, "0")
        assert_error(list(1, %{"taxId" => tax_id}), @tax_id)
      end
    end
  end
end
