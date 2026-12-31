defmodule BrasilInterface.SiconfiTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Wire
  alias BrasilInterface.Siconfi
  alias BrasilInterface.Siconfi.DcaQuery
  alias BrasilInterface.Siconfi.RgfQuery
  alias BrasilInterface.Siconfi.RreoQuery

  test "validation and option errors fail before any request" do
    assert {:error, %Error{kind: :invalid_argument, rule: "C-OPT-1"}} =
             Siconfi.get_rreo(%RreoQuery{year: 2024, period: 1, entity_code: 35}, :bad)

    assert {:error, %Error{kind: :invalid_argument, rule: "C-NET-2"}} =
             Siconfi.get_rreo(%RreoQuery{year: 2024, period: 1, entity_code: 35},
               base_url: "ftp://bad"
             )

    assert {:error, %Error{kind: :invalid_argument, rule: "C-OPT-1"}} =
             Siconfi.list_entities(:bad)

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R4"}} =
             Siconfi.get_rreo("bad")

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf("bad")

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R6"}} =
             Siconfi.get_dca("bad")

    assert {:error, %Error{kind: :invalid_input, rule: "siconfi.R4"}} =
             Siconfi.get_rreo(%RreoQuery{year: "x", period: 1, entity_code: 35})

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R4"}} =
             Siconfi.get_rreo(%RreoQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               statement_type: :bad
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R7"}} =
             Siconfi.get_rreo(%RreoQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               annex: String.duplicate("a", 257)
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R7"}} =
             Siconfi.get_rreo(%RreoQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               annex: <<0xED, 0xA0, 0x80>>
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R7"}} =
             Siconfi.get_rreo(%RreoQuery{year: 2024, period: 1, entity_code: 35, annex: "   "})

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf(%RgfQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               power: String.duplicate("E", 257)
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf(%RgfQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               power: <<0xED, 0xA0, 0x80>>
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf(%RgfQuery{year: 2024, period: 1, entity_code: 35, power: "EE"})

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf(%RgfQuery{
               year: 2024,
               period: 3,
               entity_code: 35,
               power: "E",
               periodicity: :semestral
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf(%RgfQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               power: "E",
               periodicity: :bad
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R5"}} =
             Siconfi.get_rgf(%RgfQuery{
               year: 2024,
               period: 1,
               entity_code: 35,
               power: "E",
               statement_type: :bad
             })

    assert {:error, %Error{kind: :invalid_argument, rule: "siconfi.R6"}} =
             Siconfi.get_dca(%DcaQuery{year: 0, entity_code: 35})

    assert "bad" == Wire.record("siconfi.getRreo", RreoQuery, "bad")

    assert_raise Error, fn ->
      Wire.record("siconfi.getRreo", RreoQuery, %{"extra" => 1})
    end
  end

  test "pagination, annex and shape paths are enforced" do
    non_obj = start_server("[]")

    assert {:error, %Error{kind: :upstream, rule: "siconfi.R2"}} =
             Siconfi.list_entities(base_url: non_obj)

    empty_more = start_server(~s({"items":[],"hasMore":true}))

    assert {:error, %Error{kind: :upstream, rule: "siconfi.R2"}} =
             Siconfi.list_entities(base_url: empty_more)

    bad_more = start_server(~s({"items":[],"hasMore":"yes"}))

    assert {:error, %Error{kind: :upstream, rule: "siconfi.R2"}} =
             Siconfi.list_entities(base_url: bad_more)

    bad_cap =
      start_server(
        ~s({"items":[{"cod_ibge":1,"ente":"U","capital":"9","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false})
      )

    assert {:error, %Error{kind: :upstream, rule: "siconfi.R3"}} =
             Siconfi.list_entities(base_url: bad_cap)

    bad_count =
      start_server(
        ~s({"items":[{"cod_ibge":1.5,"ente":"U","capital":"0","regiao":"BR","uf":null,"esfera":"U","exercicio":2024,"populacao":1,"cnpj":"00000000000100"}],"hasMore":false})
      )

    assert {:error, %Error{kind: :upstream, rule: "C-ERR-2"}} =
             Siconfi.list_entities(base_url: bad_count)

    rgf_body =
      ~s({"items":[{"exercicio":2024,"periodo":1,"periodicidade":"S","instituicao":"C","cod_ibge":4305371,"uf":"RS","co_poder":"E","populacao":1,"anexo":"RGF-Anexo 01","esfera":"M","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":-1.5}],"hasMore":false})

    assert {:ok, [_row]} =
             Siconfi.get_rgf(
               %RgfQuery{
                 year: 2024,
                 period: 1,
                 entity_code: 4_305_371,
                 power: "e",
                 periodicity: :semestral,
                 statement_type: :simplified,
                 annex: "RGF-Anexo 01"
               },
               base_url: start_server(rgf_body)
             )

    rreo_body =
      ~s({"items":[{"exercicio":2024,"demonstrativo":"RREO Simplificado","periodo":1,"periodicidade":"B","instituicao":"SP","cod_ibge":35,"uf":"SP","populacao":1,"anexo":"RREO-Anexo 01","esfera":"E","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":10}],"hasMore":false})

    assert {:ok, [_row]} =
             Siconfi.get_rreo(
               %RreoQuery{
                 year: 2024,
                 period: 1,
                 entity_code: 35,
                 statement_type: :simplified,
                 annex: "RREO-Anexo 01"
               },
               base_url: start_server(rreo_body)
             )

    dca_body =
      ~s({"items":[{"exercicio":2023,"instituicao":"SP","cod_ibge":35,"uf":"SP","anexo":"DCA-Anexo I-AB","rotulo":"L","coluna":"C","cod_conta":"A","conta":"D","valor":0,"populacao":1}],"hasMore":false})

    assert {:ok, [_row]} =
             Siconfi.get_dca(%DcaQuery{year: 2023, entity_code: 35, annex: "DCA-Anexo I-AB"},
               base_url: start_server(dca_body)
             )

    loop = start_server(~s({"items":[{}],"hasMore":true}))

    assert {:error, %Error{kind: :upstream, rule: "siconfi.R2"}} =
             Siconfi.list_entities(base_url: loop)
  end

  defp start_server(body) do
    {:ok, listen} =
      :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true, ip: {127, 0, 0, 1}])

    {:ok, port} = :inet.port(listen)
    parent = self()
    pid = spawn_link(fn -> serve_loop(listen, body, parent) end)

    on_exit(fn ->
      Process.unlink(pid)
      Process.exit(pid, :kill)
      :gen_tcp.close(listen)
    end)

    "http://127.0.0.1:#{port}"
  end

  defp serve_loop(listen, body, parent) do
    case :gen_tcp.accept(listen) do
      {:ok, sock} ->
        _req = :gen_tcp.recv(sock, 0, 1000)

        resp =
          "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{byte_size(body)}\r\nConnection: close\r\n\r\n#{body}"

        _sent = :gen_tcp.send(sock, resp)
        :gen_tcp.close(sock)
        send(parent, :served)
        serve_loop(listen, body, parent)

      {:error, _reason} ->
        :ok
    end
  end
end
