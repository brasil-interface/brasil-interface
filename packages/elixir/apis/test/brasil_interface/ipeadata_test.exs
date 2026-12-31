# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IpeadataTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Ipeadata
  alias BrasilInterface.Ipeadata.SeriesMetadata
  alias BrasilInterface.Ipeadata.SeriesValue

  @meta %{
    "SERCODIGO" => "S",
    "SERNOME" => "Name",
    "SERCOMENTARIO" => nil,
    "SERATUALIZACAO" => "2026-01-01T00:00:00Z",
    "BASNOME" => "Macro",
    "FNTSIGLA" => "IBGE",
    "FNTNOME" => "IBGE",
    "FNTURL" => "www.ibge.gov.br",
    "PERNOME" => "Mensal",
    "UNINOME" => "-",
    "MULNOME" => nil,
    "SERSTATUS" => "A",
    "TEMCODIGO" => {:number, "9"},
    "PAICODIGO" => "BRA",
    "SERNUMERICA" => true
  }

  test "rejects empty code, non-text, and bad options before any request" do
    assert {:error, %{kind: :invalid_argument}} = Ipeadata.get_metadata("")

    long = String.duplicate("x", 257)
    assert {:error, %{kind: :invalid_argument}} = Ipeadata.get_metadata(long)

    assert {:error, %{kind: :invalid_input, rule: "ipeadata.R1"}} = Ipeadata.get_metadata(123)
    assert {:error, %{kind: :invalid_argument}} = Ipeadata.get_values("")
    assert {:error, %{kind: :invalid_argument}} = Ipeadata.get_values("S", timeout: 0)
  end

  test "rejects non-list value envelope" do
    {:ok, sock} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(sock)

    task =
      Task.async(fn ->
        {:ok, conn} = :gen_tcp.accept(sock)
        {:ok, _req} = :gen_tcp.recv(conn, 0)
        body = "{}"

        resp =
          "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{byte_size(body)}\r\nConnection: close\r\n\r\n#{body}"

        :gen_tcp.send(conn, resp)
        :gen_tcp.close(conn)
        :gen_tcp.close(sock)
      end)

    assert {:error, %{kind: :upstream}} =
             Ipeadata.get_metadata("S", base_url: "http://127.0.0.1:#{port}")

    Task.await(task)
  end

  test "parses metadata and rejects bad theme_code or numeric flag" do
    assert %SeriesMetadata{theme_code: 9, numeric: true} =
             SeriesMetadata.read("ipeadata.getMetadata", @meta)

    assert %SeriesMetadata{numeric: nil} =
             SeriesMetadata.read("ipeadata.getMetadata", %{@meta | "SERNUMERICA" => nil})

    assert_raise Error, fn ->
      SeriesMetadata.read("ipeadata.getMetadata", %{@meta | "TEMCODIGO" => {:number, "1.5"}})
    end

    assert_raise Error, fn ->
      SeriesMetadata.read("ipeadata.getMetadata", %{
        @meta
        | "TEMCODIGO" => {:number, "2147483648"}
      })
    end

    assert_raise Error, fn ->
      SeriesMetadata.read("ipeadata.getMetadata", %{@meta | "SERNUMERICA" => "yes"})
    end
  end

  test "expands scientific notation, integers, zeros, and handles null and bad shapes" do
    raw = %{
      "SERCODIGO" => "S",
      "VALDATA" => "1979-12-01T00:00:00-02:00",
      "VALVALOR" => {:number, "7.6183E-09"},
      "NIVNOME" => "",
      "TERCODIGO" => ""
    }

    assert %SeriesValue{date: "1979-12-01", value: "0.0000000076183"} =
             SeriesValue.read("ipeadata.getValues", raw)

    assert %SeriesValue{value: "0"} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => {:number, "-0.0"}})

    assert %SeriesValue{value: "12"} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => {:number, "12.0"}})

    assert %SeriesValue{value: "12"} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => {:number, "12"}})

    assert %SeriesValue{value: "12.5"} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => {:number, "12.50"}})

    assert %SeriesValue{value: nil} =
             SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => nil})

    assert_raise Error, fn ->
      SeriesValue.read("ipeadata.getValues", %{raw | "VALDATA" => "bad"})
    end

    assert_raise Error, fn ->
      SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => "1"})
    end

    assert_raise Error, fn ->
      SeriesValue.read("ipeadata.getValues", %{raw | "VALVALOR" => {:number, "bad"}})
    end
  end
end
