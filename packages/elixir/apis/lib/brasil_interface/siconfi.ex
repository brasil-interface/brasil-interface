# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Siconfi do
  @moduledoc """
  Tesouro Nacional SICONFI ORDS client: entes, RREO, RGF and DCA (siconfi.R1 to R10).
  No key required.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Siconfi.Query

  @base_url "https://apidatalake.tesouro.gov.br"
  @prefix "/ords/siconfi/tt"
  @max_pages 20
  @count_max 9_007_199_254_740_991

  @doc "Lists the federative entities registered in SICONFI (`/entes`)."
  @spec list_entities(keyword() | nil) :: {:ok, [map()]} | {:error, Error.t()}
  def list_entities(opts \\ []) do
    fun = "siconfi.listEntities"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, rows} <- fetch_all(client, fun, "#{@prefix}/entes") do
      Http.shaped(fun, fn -> Enum.map(rows, &entity_of(fun, &1)) end)
    end
  end

  @doc "Queries rows from the Summary Budget Execution Report (`/rreo`)."
  @spec get_rreo(term(), keyword() | nil) :: {:ok, [map()]} | {:error, Error.t()}
  def get_rreo(query, opts \\ []) do
    fun = "siconfi.getRreo"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, path} <- Query.rreo_path(fun, query),
         {:ok, rows} <- fetch_all(client, fun, path) do
      Http.shaped(fun, fn -> Enum.map(rows, &rreo_of(fun, &1)) end)
    end
  end

  @doc "Queries rows from the Fiscal Management Report (`/rgf`)."
  @spec get_rgf(term(), keyword() | nil) :: {:ok, [map()]} | {:error, Error.t()}
  def get_rgf(query, opts \\ []) do
    fun = "siconfi.getRgf"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, path} <- Query.rgf_path(fun, query),
         {:ok, rows} <- fetch_all(client, fun, path) do
      Http.shaped(fun, fn -> Enum.map(rows, &rgf_of(fun, &1)) end)
    end
  end

  @doc "Queries rows from the Annual Accounts Statement (`/dca`)."
  @spec get_dca(term(), keyword() | nil) :: {:ok, [map()]} | {:error, Error.t()}
  def get_dca(query, opts \\ []) do
    fun = "siconfi.getDca"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, path} <- Query.dca_path(fun, query),
         {:ok, rows} <- fetch_all(client, fun, path) do
      Http.shaped(fun, fn -> Enum.map(rows, &dca_of(fun, &1)) end)
    end
  end

  defp fetch_all(client, fun, path), do: do_fetch_all(client, fun, path, 0, 0, [])

  defp do_fetch_all(_client, fun, _path, _offset, @max_pages, _acc),
    do: {:error, Error.new(:upstream, fun, "#{fun}: too many pages", "siconfi.R2")}

  defp do_fetch_all(client, fun, path, offset, page, acc) do
    sep = if String.contains?(path, "?"), do: "&", else: "?"
    page_path = if offset == 0, do: path, else: "#{path}#{sep}offset=#{offset}"

    with {:ok, body} <- Http.get_json(client, page_path, nil, true, "siconfi.R9"),
         {:ok, items, has_more} <- unwrap_page(fun, body) do
      if has_more do
        do_fetch_all(client, fun, path, offset + length(items), page + 1, [items | acc])
      else
        pages = Enum.reverse([items | acc])
        {:ok, Enum.concat(pages)}
      end
    end
  end

  defp unwrap_page(fun, body) when is_map(body) do
    with {:ok, items} when is_list(items) <- Map.fetch(body, "items"),
         {:ok, has_more} when is_boolean(has_more) <- Map.fetch(body, "hasMore") do
      if has_more and items == [],
        do:
          {:error,
           Error.new(:upstream, fun, "#{fun}: empty page with hasMore=true", "siconfi.R2")},
        else: {:ok, items, has_more}
    else
      _other ->
        {:error,
         Error.new(:upstream, fun, "#{fun}: reply missing items or hasMore", "siconfi.R2")}
    end
  end

  defp unwrap_page(fun, _body),
    do:
      {:error, Error.new(:upstream, fun, "#{fun}: reply missing items or hasMore", "siconfi.R2")}

  defp whole(fun, raw, key) do
    text = Shape.decimal(fun, raw, key)

    if Regex.match?(~r/\A[0-9]+\z/, text) and String.to_integer(text) <= @count_max,
      do: String.to_integer(text),
      else: raise(Shape.mismatch(fun))
  end

  defp capital_of(fun, value) do
    case Text.trim(value) do
      "1" -> true
      "0" -> false
      _other -> raise Error.new(:upstream, fun, "#{fun}: invalid capital flag", "siconfi.R3")
    end
  end

  defp entity_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      ibge_code: whole(fun, obj, "cod_ibge"),
      name: Shape.text(fun, obj, "ente"),
      is_capital: capital_of(fun, Shape.text(fun, obj, "capital")),
      region: Shape.text(fun, obj, "regiao"),
      uf: Shape.optional_text(fun, obj, "uf"),
      sphere: Shape.text(fun, obj, "esfera"),
      year: whole(fun, obj, "exercicio"),
      population: whole(fun, obj, "populacao"),
      cnpj: Shape.text(fun, obj, "cnpj")
    }
  end

  defp rreo_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      year: whole(fun, obj, "exercicio"),
      statement_type: Shape.text(fun, obj, "demonstrativo"),
      period: whole(fun, obj, "periodo"),
      periodicity: Shape.text(fun, obj, "periodicidade"),
      institution: Shape.text(fun, obj, "instituicao"),
      ibge_code: whole(fun, obj, "cod_ibge"),
      uf: Shape.text(fun, obj, "uf"),
      population: whole(fun, obj, "populacao"),
      annex: Shape.text(fun, obj, "anexo"),
      sphere: Shape.text(fun, obj, "esfera"),
      label: Shape.text(fun, obj, "rotulo"),
      column: Shape.text(fun, obj, "coluna"),
      account_code: Shape.text(fun, obj, "cod_conta"),
      account: Shape.text(fun, obj, "conta"),
      value: Shape.decimal(fun, obj, "valor")
    }
  end

  defp rgf_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      year: whole(fun, obj, "exercicio"),
      period: whole(fun, obj, "periodo"),
      periodicity: Shape.text(fun, obj, "periodicidade"),
      institution: Shape.text(fun, obj, "instituicao"),
      ibge_code: whole(fun, obj, "cod_ibge"),
      uf: Shape.text(fun, obj, "uf"),
      power: Shape.text(fun, obj, "co_poder"),
      population: whole(fun, obj, "populacao"),
      annex: Shape.text(fun, obj, "anexo"),
      sphere: Shape.text(fun, obj, "esfera"),
      label: Shape.text(fun, obj, "rotulo"),
      column: Shape.text(fun, obj, "coluna"),
      account_code: Shape.text(fun, obj, "cod_conta"),
      account: Shape.text(fun, obj, "conta"),
      value: Shape.decimal(fun, obj, "valor")
    }
  end

  defp dca_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %{
      year: whole(fun, obj, "exercicio"),
      institution: Shape.text(fun, obj, "instituicao"),
      ibge_code: whole(fun, obj, "cod_ibge"),
      uf: Shape.text(fun, obj, "uf"),
      annex: Shape.text(fun, obj, "anexo"),
      label: Shape.text(fun, obj, "rotulo"),
      column: Shape.text(fun, obj, "coluna"),
      account_code: Shape.text(fun, obj, "cod_conta"),
      account: Shape.text(fun, obj, "conta"),
      value: Shape.decimal(fun, obj, "valor"),
      population: whole(fun, obj, "populacao")
    }
  end
end
