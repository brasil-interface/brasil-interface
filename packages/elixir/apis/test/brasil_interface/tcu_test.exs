defmodule BrasilInterface.TcuTest do
  # TCU Open Data unit tests covering branches not hit by the shared replay cases.
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Tcu

  @ruling %{
    "key" => "ACORDAO-COMPLETO-0000001",
    "tipo" => "ACÓRDÃO DE RELAÇÃO",
    "anoAcordao" => "2025",
    "titulo" => "Acórdão 1/2025 - Plenário",
    "numeroAcordao" => "1",
    "numeroAta" => nil,
    "colegiado" => "Plenário",
    "dataSessao" => "01/02/2025",
    "relator" => "Relator Exemplo",
    "situacao" => "OFICIALIZADO",
    "sumario" => nil,
    "urlArquivo" => nil,
    "urlArquivoPdf" => nil,
    "urlAcordao" => nil
  }

  defp serve(status, body) do
    {:ok, listen} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listen)

    pid =
      spawn(fn ->
        with {:ok, socket} <- :gen_tcp.accept(listen, 5_000),
             {:ok, _req} <- :gen_tcp.recv(socket, 0, 5_000) do
          payload =
            "HTTP/1.1 #{status} OK\r\ncontent-type: application/json\r\ncontent-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n#{body}"

          :ok = :gen_tcp.send(socket, payload)
          :gen_tcp.close(socket)
        end

        :gen_tcp.close(listen)
      end)

    on_exit(fn ->
      Process.exit(pid, :kill)
      :gen_tcp.close(listen)
    end)

    "http://127.0.0.1:#{port}"
  end

  test "rejects malformed DD/MM/YYYY session dates and invalid optional text fields as upstream" do
    bad_date = JSON.encode!([Map.put(@ruling, "dataSessao", "2025-02-01")])
    url = serve(200, bad_date)
    assert {:error, %Error{kind: :upstream}} = Tcu.list_rulings(0, 1, base_url: url)

    bad_opt = JSON.encode!([Map.put(@ruling, "sumario", 42)])
    url2 = serve(200, bad_opt)
    assert {:error, %Error{kind: :upstream}} = Tcu.list_rulings(0, 1, base_url: url2)

    missing_opt = JSON.encode!([Map.delete(@ruling, "sumario")])
    url3 = serve(200, missing_opt)
    assert {:error, %Error{kind: :upstream}} = Tcu.list_rulings(0, 1, base_url: url3)
  end

  test "list_rulings! and list_debarred_companies! raise on error" do
    assert_raise Error, fn -> Tcu.list_rulings!(-1, 1) end
    url = serve(404, "")
    assert_raise Error, fn -> Tcu.list_debarred_companies!(base_url: url) end
  end

  test "list_rulings/3 and list_debarred_companies/1 return parsed rows" do
    url = serve(200, JSON.encode!([@ruling]))

    assert {:ok, [%{session_date: "2025-02-01", summary: nil}]} =
             Tcu.list_rulings(0, 1, base_url: url)

    debarred_url = serve(200, JSON.encode!([%{"tipoRegistro" => "CPF"}]))
    assert {:ok, []} = Tcu.list_debarred_companies(base_url: debarred_url)
  end
end
