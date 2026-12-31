defmodule BrasilInterface.PncpTest do
  use ExUnit.Case, async: true

  alias BrasilInterface.Apis.Wire
  alias BrasilInterface.Pncp
  alias BrasilInterface.Pncp.Decode
  alias BrasilInterface.Pncp.TenderQuery

  @sample_tender ~s({"numeroControlePNCP":"1","numeroCompra":"PE1","anoCompra":2026,"processo":"P1","orgaoEntidade":{"cnpj":"11222333000181","razaoSocial":"ORG"},"unidadeOrgao":{"nomeUnidade":"U","municipioNome":"M","ufSigla":"SP"},"modalidadeId":6,"modalidadeNome":"Pregao","situacaoCompraNome":"OK","objetoCompra":"Obj","valorTotalEstimado":10.5,"dataPublicacaoPncp":"2026-12-01T00:00:00"})

  test "list_tenders validates query before requesting" do
    bad = [
      {:not_a_query, :invalid_argument},
      {%TenderQuery{start_date: 123, end_date: "2026-12-02", modality: 6}, :invalid_argument},
      {%TenderQuery{start_date: "bad", end_date: "2026-12-02", modality: 6}, :invalid_input},
      {%TenderQuery{start_date: "2026-02-30", end_date: "2026-03-01", modality: 6},
       :invalid_input},
      {%TenderQuery{start_date: "2026-12-05", end_date: "2026-12-01", modality: 6},
       :invalid_argument},
      {%TenderQuery{start_date: "2026-12-01", end_date: "2026-12-02", modality: 0},
       :invalid_argument},
      {%TenderQuery{start_date: "2026-12-01", end_date: "2026-12-02", modality: 6, page: 0},
       :invalid_argument}
    ]

    for {query, kind} <- bad do
      assert {:error, %{kind: ^kind}} = Pncp.list_tenders(query)
    end
  end

  test "get_organ validates CNPJ before requesting" do
    assert {:error, %{kind: :invalid_argument}} =
             "1"
             |> String.duplicate(257)
             |> Pncp.get_organ()

    assert {:error, %{kind: :invalid_argument}} = Pncp.get_organ("123")
    assert {:error, %{kind: :invalid_input}} = Pncp.get_organ(123)
  end

  test "wire record handles non-maps and rejects unknown fields" do
    assert Wire.record("pncp.listTenders", TenderQuery, "raw") == "raw"

    assert_raise BrasilInterface.Apis.Error, fn ->
      Wire.record("pncp.listTenders", TenderQuery, %{"extra" => 1})
    end
  end

  test "decode rejects malformed tender and organ payloads" do
    bad_tenders = [
      "not-json",
      ~s({"data":"bad"}),
      ~s({"data":["x"],"paginasRestantes":0}),
      ~s({"data":[#{@sample_tender}]}),
      String.replace(
        ~s({"data":[#{@sample_tender}],"paginasRestantes":0}),
        ~s("anoCompra":2026),
        ~s("anoCompra":1.5)
      ),
      String.replace(
        ~s({"data":[#{@sample_tender}],"paginasRestantes":0}),
        ~s("anoCompra":2026),
        ~s("anoCompra":"x")
      ),
      String.replace(
        ~s({"data":[#{@sample_tender}],"paginasRestantes":0}),
        ~s("anoCompra":2026),
        ~s("anoCompra":9007199254740993)
      ),
      String.replace(~s({"data":[#{@sample_tender}],"paginasRestantes":0}), ~s("P1"), "123")
    ]

    for body <- bad_tenders do
      assert {:error, %{kind: :upstream}} =
               Decode.tenders("pncp.listTenders", %{status: 200, text: body})
    end

    last = ~s({"data":[#{@sample_tender}],"numeroPagina":2,"totalPaginas":2})

    assert {:ok, %{has_more: false}} =
             Decode.tenders("pncp.listTenders", %{status: 200, text: last})

    bad_organ =
      ~s({"cnpj":"11222333000181","razaoSocial":"X","statusAtivo":"yes","validado":true})

    assert {:error, %{kind: :upstream}} =
             Decode.organ("pncp.getOrgan", %{status: 200, text: bad_organ})
  end
end
