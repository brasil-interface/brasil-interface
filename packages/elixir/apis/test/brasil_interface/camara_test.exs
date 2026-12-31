defmodule BrasilInterface.CamaraTest do
  # Bang twins, malformed payloads, and optional object branches for BrasilInterface.Camara.
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Camara
  alias BrasilInterface.Camara.Bill
  alias BrasilInterface.Camara.BillPage
  alias BrasilInterface.Camara.BillSummary
  alias BrasilInterface.Camara.Deputy
  alias BrasilInterface.Camara.DeputySummary

  @deputy_status %{
    "nome" => "Albuquerque",
    "siglaPartido" => "REPUBLICANOS",
    "siglaUf" => "RR",
    "idLegislatura" => {:number, "57"},
    "situacao" => "Exercício",
    "email" => "dep@camara.leg.br",
    "urlFoto" => nil,
    "gabinete" => nil
  }

  @deputy %{
    "id" => {:number, "220538"},
    "nomeCivil" => "Nome",
    "ultimoStatus" => @deputy_status,
    "escolaridade" => nil,
    "ufNascimento" => nil,
    "municipioNascimento" => nil,
    "urlWebsite" => nil
  }

  @bill %{
    "id" => {:number, "2196833"},
    "siglaTipo" => "PEC",
    "codTipo" => {:number, "136"},
    "numero" => {:number, "45"},
    "ano" => {:number, "2019"},
    "ementa" => "Ementa",
    "dataApresentacao" => nil,
    "descricaoTipo" => nil,
    "ementaDetalhada" => nil,
    "keywords" => nil,
    "statusProposicao" => nil,
    "urlInteiroTeor" => nil
  }

  test "bang twins and default-arg calls validate input" do
    assert {:error, %Error{kind: :invalid_argument}} = Camara.list_deputies("XX")
    assert {:error, %Error{kind: :invalid_argument}} = Camara.get_deputy(0)
    assert {:error, %Error{kind: :invalid_argument}} = Camara.get_bill(0)
    assert_raise Error, fn -> Camara.list_deputies!("XX") end
    assert_raise Error, fn -> Camara.get_deputy!(0) end
    assert_raise Error, fn -> Camara.list_bills!("", 2023, 1) end
    assert_raise Error, fn -> Camara.get_bill!(0) end
  end

  test "validates billType edge cases before any request" do
    assert {:error, %Error{kind: :invalid_argument, field: "billType"}} =
             Camara.list_bills("ıſ", 2023, 1)

    assert {:error, %Error{kind: :invalid_input, field: "billType"}} =
             Camara.list_bills(<<0xFF>>, 2023, 1)

    long = String.duplicate("x", 257)

    assert {:error, %Error{kind: :invalid_argument, field: "billType"}} =
             Camara.list_bills(long, 2023, 1)

    assert {:error, %Error{kind: :invalid_input, field: "page"}} =
             Camara.list_bills("PL", 2024, "1")
  end

  test "readers reject missing keys, bad ints, and bad nested objects" do
    assert_raise Error, fn -> DeputySummary.read("f", %{"id" => {:number, "0"}}) end
    assert_raise Error, fn -> BillSummary.read("f", %{"id" => {:number, "0"}}) end
    assert_raise Error, fn -> Deputy.read("f", Map.put(@deputy, "id", {:number, "0"})) end

    assert_raise Error, fn ->
      Deputy.read("f", put_in(@deputy, ["ultimoStatus", "gabinete"], "x"))
    end

    assert_raise Error, fn -> Bill.read("f", Map.put(@bill, "id", {:number, "0"})) end
    assert_raise Error, fn -> Bill.read("f", Map.put(@bill, "statusProposicao", "x")) end

    assert_raise Error, fn -> BillPage.read("f", %{"dados" => [], "links" => "bad"}) end
  end

  test "readers handle null cabinet and null statusProposicao" do
    dep = Deputy.read("f", @deputy)
    assert dep.email == "dep@camara.leg.br"

    bill = Bill.read("f", @bill)
    assert bill.status == nil
    assert bill.status_body == nil
  end

  test "missing dados envelope raises upstream" do
    {:ok, socket} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(socket)

    task =
      Task.async(fn ->
        {:ok, conn} = :gen_tcp.accept(socket)
        {:ok, _req} = :gen_tcp.recv(conn, 0, 5_000)

        body = "{}"

        :gen_tcp.send(
          conn,
          "HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n#{body}"
        )

        :gen_tcp.close(conn)
      end)

    assert {:error, %Error{kind: :upstream}} =
             Camara.list_deputies("RR", base_url: "http://127.0.0.1:#{port}")

    Task.await(task)
    :gen_tcp.close(socket)
  end
end
