# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.ReceivedInvoiceCasesTest do
  # The shared cases of receivedInvoice, which every language must answer alike: the arguments here, the replies
  # below.
  use ExUnit.Case, async: true

  import BrasilInterface.Apis.ReceivedInvoiceServer

  @cases BrasilInterface.Apis.ReceivedInvoiceServer.cases()
  @fields ~w(certificatePem privateKeyPem taxId environment stateCode)
  @known %{
    "listSince" => ["afterNsu" | @fields],
    "getByNsu" => ["nsu" | @fields],
    "getByKey" => ["key" | @fields]
  }

  # A struct has no field that is not in the signature, and OTP takes a key of 1024 bits and any version.
  @arguments Enum.reject(@cases["arguments"], fn given ->
               Enum.any?(["refusesWeakKey", "checksVersion"], &(&1 in (given["needs"] || []))) or
                 Map.keys(given["request"] || %{}) -- @known[given["fn"]] != []
             end)

  for given <- @arguments do
    @given given
    test "arguments #{given["id"]}" do
      port = serve_reply(%{"text" => "empty"})
      fun = @given["fn"]
      options = options_for(port, @given["options"] || %{})
      result = call(fun, request(fun, @given["request"]), options)

      case @given["expect"] do
        %{"error" => error} ->
          assert_error(result, error)
          assert requests() == 0

        %{"sends" => content} ->
          assert {:ok, _empty} = result
          assert_received {:request, seen}
          assert requests() == 0
          wanted = @cases["request"]

          assert {seen.method, seen.path, seen.client} ==
                   {wanted["method"], wanted["path"], company()}

          assert seen.body == String.replace(wanted["body"], "{content}", content)
          for {name, value} <- wanted["headers"], do: assert(seen.headers[name] == value)
      end
    end
  end
end

# A module for each function: they run side by side.
for {module, fun} <- [
      {BrasilInterface.ReceivedInvoiceRepliesTest.ListSince, "listSince"},
      {BrasilInterface.ReceivedInvoiceRepliesTest.GetByNsu, "getByNsu"},
      {BrasilInterface.ReceivedInvoiceRepliesTest.GetByKey, "getByKey"}
    ] do
  defmodule module do
    use ExUnit.Case, async: true

    import BrasilInterface.Apis.ReceivedInvoiceServer

    @fun fun

    for %{"expect" => %{^fun => expect}} = given <- cases()["replies"] do
      @given given
      @expect expect
      test "replies #{given["id"]} #{fun}" do
        port = serve_reply(@given["reply"])
        result = call(@fun, request(@fun, @given["request"] || %{}), options_for(port))

        case @expect do
          %{"error" => error} ->
            assert_error(result, error)

          %{"returns" => wanted} ->
            assert {:ok, value} = result
            assert plain(value) == returns(@given["reply"], wanted)
        end

        assert requests() == 1
      end
    end
  end
end
