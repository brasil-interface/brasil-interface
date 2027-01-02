# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Bndes do
  @moduledoc """
  BNDES Dados Abertos CKAN v3 catalog client (bndes.R1 to R8). No key.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Bndes.Dataset
  alias BrasilInterface.Bndes.DatasetPage
  alias BrasilInterface.Bndes.DatasetSearchQuery
  alias BrasilInterface.Bndes.Parser

  @base_url "https://dadosabertos.bndes.gov.br"
  @page_size 20
  @max_whole 9_007_199_254_740_991
  @max_page div(@max_whole, @page_size)

  @doc "Search public datasets in the BNDES CKAN v3 catalog (20 per page)."
  @spec search_datasets(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, DatasetPage.t()} | {:error, Error.t()}
  def search_datasets(query, opts \\ []) do
    fun = "bndes.searchDatasets"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, {text, page}} <- parse_query(fun, query),
         start = (page - 1) * @page_size,
         path =
           "/api/3/action/package_search?q=#{encode(text)}&rows=#{@page_size}&start=#{start}",
         {:ok, body} <- Http.get_json(client, path, nil, :signed, "C-ERR-2") do
      Http.shaped(fun, fn -> Parser.parse_page(fun, body, start) end)
    end
  end

  @doc "Like `search_datasets/2`, raising on error."
  @spec search_datasets!(term(), [BrasilInterface.Apis.option()] | nil) :: DatasetPage.t()
  def search_datasets!(query, opts \\ []) do
    query
    |> search_datasets(opts)
    |> Error.unwrap!()
  end

  @doc "Fetch metadata and resources for a BNDES dataset by slug or UUID (`nil` on HTTP 404)."
  @spec get_dataset(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, Dataset.t() | nil} | {:error, Error.t()}
  def get_dataset(name, opts \\ []) do
    fun = "bndes.getDataset"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, text} <- clean_text(fun, "name", "bndes.R2", name, :input),
         {:ok, reply} <- Http.get(client, "/api/3/action/package_show?id=#{encode(text)}") do
      dataset_reply(fun, reply)
    end
  end

  @doc "Like `get_dataset/2`, raising on error."
  @spec get_dataset!(term(), [BrasilInterface.Apis.option()] | nil) :: Dataset.t() | nil
  def get_dataset!(name, opts \\ []) do
    name
    |> get_dataset(opts)
    |> Error.unwrap!()
  end

  defp dataset_reply(_fun, %{status: 404}), do: {:ok, nil}

  defp dataset_reply(fun, reply),
    do: Http.shaped(fun, fn -> Parser.parse_dataset(fun, Http.json(reply.text, :signed)) end)

  defp encode(text), do: URI.encode(text, &URI.char_unreserved?/1)

  defp parse_query(fun, %DatasetSearchQuery{query: q, page: page}) do
    with {:ok, text} <- clean_text(fun, "query", "bndes.R1", q, :argument),
         {:ok, p} <- check_page(fun, page) do
      {:ok, {text, p}}
    end
  end

  defp parse_query(fun, _other),
    do: {:error, Error.bad_argument(fun, "query", "bndes.R1", "#{fun}: query must be an object")}

  defp check_page(_fun, nil), do: {:ok, 1}
  defp check_page(_fun, p) when is_integer(p) and p >= 1 and p <= @max_page, do: {:ok, p}

  defp check_page(fun, _bad),
    do: {:error, Error.bad_argument(fun, "page", "bndes.R1", "#{fun}: page is out of range")}

  defp clean_text(fun, field, rule, value, not_text_kind) do
    cond do
      Text.over_cap?(value) ->
        {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        err =
          if not_text_kind == :input,
            do: Error.bad_input(fun, field, rule, "#{fun}: #{field} is not valid text"),
            else: Error.bad_argument(fun, field, rule, "#{fun}: #{field} is not valid text")

        {:error, err}

      true ->
        case Text.trim(value) do
          "" -> {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} is empty")}
          trimmed -> {:ok, trimmed}
        end
    end
  end
end
