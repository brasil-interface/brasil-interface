# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidraTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Wire
  alias BrasilInterface.IbgeSidra
  alias BrasilInterface.IbgeSidra.SidraClassificationFilter
  alias BrasilInterface.IbgeSidra.SidraQuery

  defp valid do
    %SidraQuery{
      table: "1612",
      territory_level: "1",
      territory: "all",
      variable: "214",
      period: "2023"
    }
  end

  defp serve_once(status, body) do
    {:ok, socket} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(socket)

    spawn(fn ->
      {:ok, conn} = :gen_tcp.accept(socket)
      {:ok, _req} = :gen_tcp.recv(conn, 0)

      resp =
        "HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{byte_size(body)}\r\nConnection: close\r\n\r\n#{body}"

      :ok = :gen_tcp.send(conn, resp)
      :gen_tcp.close(conn)
      :gen_tcp.close(socket)
    end)

    "http://127.0.0.1:#{port}"
  end

  test "validates query struct and fields" do
    assert {:error, %Error{kind: :invalid_argument, field: "query"}} = IbgeSidra.query("bad")

    assert {:error, %Error{kind: :invalid_argument, field: "table"}} =
             IbgeSidra.query(%{valid() | table: 123})

    assert {:error, %Error{kind: :invalid_argument, field: "table"}} =
             IbgeSidra.query(%{valid() | table: String.duplicate("1", 257)})

    assert {:error, %Error{kind: :invalid_argument, field: "table"}} =
             IbgeSidra.query(%{valid() | table: "  "})

    assert {:error, %Error{kind: :invalid_argument, field: "table"}} =
             IbgeSidra.query(%{valid() | table: "abc"})

    assert {:error, %Error{kind: :invalid_argument, field: "classifications"}} =
             IbgeSidra.query(%{valid() | classifications: "bad"})

    too_many =
      Enum.map(1..11, fn i -> %SidraClassificationFilter{id: "#{i}", categories: "all"} end)

    assert {:error, %Error{kind: :invalid_argument, field: "classifications"}} =
             IbgeSidra.query(%{valid() | classifications: too_many})

    assert {:error, %Error{kind: :invalid_argument, field: "classifications"}} =
             IbgeSidra.query(%{valid() | classifications: ["bad"]})

    assert {:error, %Error{kind: :invalid_argument, field: "extra"}} =
             IbgeSidra.query(%{
               valid()
               | classifications: [%{"id" => "81", "categories" => "all", "extra" => "x"}]
             })

    assert {:error, %Error{kind: :invalid_argument, field: "id"}} =
             IbgeSidra.query(%{
               valid()
               | classifications: [%SidraClassificationFilter{id: "x", categories: "all"}]
             })

    assert_raise Error, fn -> IbgeSidra.query!("bad") end
    assert "bad" == Wire.record("ibgeSidra.query", SidraQuery, "bad")
  end

  test "rejects malformed rows and values with upstream" do
    hdr = "{\"NC\":\"Nível Territorial (Código)\",\"V\":\"Valor\"}"

    dims =
      "\"D1C\":\"1\",\"D1N\":\"B\",\"D2C\":\"2\",\"D2N\":\"V\",\"D3C\":\"2023\",\"D3N\":\"2023\""

    bodies = [
      "[{\"NC\":\"Nível Territorial (Código)\",\"V\":\"Valor\",\"D4N\":123}]",
      "[#{hdr},1]",
      "[#{hdr},{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"a\",#{dims}}]",
      "[#{hdr},{\"NC\":\"1\",\"NN\":\"B\",\"V\":\"AB\",#{dims}}]",
      "[#{hdr},{\"NC\":1,\"NN\":\"B\",\"V\":\"1\",#{dims}}]",
      "[#{hdr},{\"NC\":\"1\",\"NN\":\"B\",\"MC\":1,\"V\":\"1\",#{dims}}]"
    ]

    for body <- bodies do
      url = serve_once(200, body)

      assert {:error, %Error{kind: :upstream, rule: "C-ERR-2"}} =
               IbgeSidra.query(valid(), base_url: url)
    end

    ok_body = "[#{hdr},{\"NC\":\"1\",\"NN\":\"B\",\"MC\":null,\"V\":\"10.00\",#{dims}}]"
    url = serve_once(200, ok_body)

    query_with_filter = %{
      valid()
      | classifications: [%SidraClassificationFilter{id: "81", categories: "all"}]
    }

    assert {:ok, [%{unit_code: nil, value: "10.00"}]} =
             IbgeSidra.query(query_with_filter, base_url: url)
  end
end
