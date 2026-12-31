# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Pncp.Decode do
  @moduledoc false

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Pncp.Organ
  alias BrasilInterface.Pncp.Tender
  alias BrasilInterface.Pncp.TenderPage

  @whole_max 9_007_199_254_740_991

  @doc false
  @spec tenders(String.t(), map()) :: {:ok, TenderPage.t()} | {:error, Error.t()}
  def tenders(fun, %{status: 404}),
    do:
      {:error,
       %Error{kind: :not_found, function: fun, message: "#{fun}: HTTP 404", rule: "pncp.R7"}}

  def tenders(_fun, %{status: 204}),
    do: {:ok, %TenderPage{items: [], has_more: false}}

  def tenders(fun, %{text: text}) do
    Http.shaped(fun, fn ->
      body = Http.json(text, true)
      rows = fetch_list!(fun, body, "data")
      items = Enum.map(rows, &tender_of(fun, &1))
      %TenderPage{items: items, has_more: has_more_of!(fun, body)}
    end)
  end

  @doc false
  @spec organ(String.t(), map()) :: {:ok, Organ.t() | nil} | {:error, Error.t()}
  def organ(_fun, %{status: 404}), do: {:ok, nil}

  def organ(fun, %{text: text}) do
    Http.shaped(fun, fn ->
      body = Shape.object(fun, Http.json(text))

      %Organ{
        cnpj: Shape.text(fun, body, "cnpj"),
        legal_name: Shape.text(fun, body, "razaoSocial"),
        trade_name: opt_str!(fun, body, "nomeFantasia"),
        legal_nature_code: opt_str!(fun, body, "codigoNaturezaJuridica"),
        legal_nature: opt_str!(fun, body, "descricaoNaturezaJuridica"),
        sphere: opt_str!(fun, body, "esferaId"),
        power: opt_str!(fun, body, "poderId"),
        status: opt_str!(fun, body, "situacaoCadastral"),
        active: req_bool!(fun, body, "statusAtivo"),
        validated: req_bool!(fun, body, "validado")
      }
    end)
  end

  defp tender_of(fun, row) when is_map(row) do
    base = tender_identity(fun, row)
    org = tender_org(fun, row)
    meta = tender_meta(fun, row)

    tender =
      base
      |> Map.merge(org)
      |> Map.merge(meta)

    struct!(Tender, tender)
  end

  defp tender_of(fun, _row), do: raise(Shape.mismatch(fun))

  defp tender_identity(fun, row) do
    %{
      control_number: Shape.text(fun, row, "numeroControlePNCP"),
      purchase_number: Shape.text(fun, row, "numeroCompra"),
      year: whole_of!(fun, Map.get(row, "anoCompra")),
      process: opt_str!(fun, row, "processo")
    }
  end

  defp tender_org(fun, row) do
    organ = Shape.nested(fun, row, "orgaoEntidade")
    unit = Shape.nested(fun, row, "unidadeOrgao")

    %{
      organ_cnpj: Shape.text(fun, organ, "cnpj"),
      organ_name: Shape.text(fun, organ, "razaoSocial"),
      unit_name: Shape.text(fun, unit, "nomeUnidade"),
      municipality: Shape.text(fun, unit, "municipioNome"),
      uf: Shape.text(fun, unit, "ufSigla")
    }
  end

  defp tender_meta(fun, row) do
    %{
      modality_id: whole_of!(fun, Map.get(row, "modalidadeId")),
      modality_name: Shape.text(fun, row, "modalidadeNome"),
      status: Shape.text(fun, row, "situacaoCompraNome"),
      description: Shape.text(fun, row, "objetoCompra"),
      estimated_total: opt_decimal!(fun, row, "valorTotalEstimado"),
      published_at: Shape.text(fun, row, "dataPublicacaoPncp")
    }
  end

  defp has_more_of!(fun, body) do
    cond do
      Map.has_key?(body, "paginasRestantes") and not is_nil(body["paginasRestantes"]) ->
        whole_of!(fun, body["paginasRestantes"]) > 0

      Map.has_key?(body, "numeroPagina") and Map.has_key?(body, "totalPaginas") ->
        whole_of!(fun, body["numeroPagina"]) < whole_of!(fun, body["totalPaginas"])

      true ->
        raise Shape.mismatch(fun)
    end
  end

  defp fetch_list!(fun, body, key) when is_map(body) do
    case Map.fetch(body, key) do
      {:ok, list} when is_list(list) -> list
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp fetch_list!(fun, _body, _key), do: raise(Shape.mismatch(fun))

  defp opt_str!(fun, row, key) do
    case Map.get(row, key) do
      nil -> nil
      val when is_binary(val) -> val
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp req_bool!(fun, row, key) do
    case Map.fetch(row, key) do
      {:ok, val} when is_boolean(val) -> val
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp whole_of!(fun, {:number, text}) when is_binary(text) do
    if Regex.match?(~r/\A[0-9]+\z/, text) do
      num = String.to_integer(text)
      if num <= @whole_max, do: num, else: raise(Shape.mismatch(fun))
    else
      raise Shape.mismatch(fun)
    end
  end

  defp whole_of!(fun, _val), do: raise(Shape.mismatch(fun))

  defp opt_decimal!(fun, row, field) do
    case Map.get(row, field) do
      nil -> nil
      _val -> Shape.decimal(fun, row, field)
    end
  end
end
