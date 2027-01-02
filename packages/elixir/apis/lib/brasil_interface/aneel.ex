# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel do
  @moduledoc """
  ANEEL Dados Abertos CKAN v3 client (aneel.R1 to R9). No key.

  `base_url`, `timeout` (milliseconds) and `user_agent` are the client options (C-NET-5).
  """

  alias BrasilInterface.Aneel.DatasetPage
  alias BrasilInterface.Aneel.DatasetSearchQuery
  alias BrasilInterface.Aneel.TariffFlagPage
  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Text

  @base_url "https://dadosabertos.aneel.gov.br"
  @resource_id "0591b8f6-fe54-437b-b72b-1aa2efd46e42"
  @flag_page_size 50
  @dataset_page_size 20
  @max_page 1_000_000

  @doc "Lists one page of ANEEL activated electricity tariff flags (50 per page)."
  @spec list_tariff_flags(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, TariffFlagPage.t()} | {:error, Error.t()}
  def list_tariff_flags(page \\ 1, opts \\ []) do
    fun = "aneel.listTariffFlags"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, valid_page} <- check_page(fun, page),
         offset = (valid_page - 1) * @flag_page_size,
         path =
           "/api/3/action/datastore_search?resource_id=#{@resource_id}&limit=#{@flag_page_size}&offset=#{offset}",
         {:ok, body} <- Http.get_json(client, path, nil, true, "aneel.R7") do
      Http.shaped(fun, fn -> TariffFlagPage.read(fun, body, offset) end)
    end
  end

  @doc "Searches public ANEEL datasets by text (20 results per page)."
  @spec search_datasets(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, DatasetPage.t()} | {:error, Error.t()}
  def search_datasets(query, opts \\ []) do
    fun = "aneel.searchDatasets"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, {text, page}} <- parse_query(fun, query),
         start = (page - 1) * @dataset_page_size,
         encoded = URI.encode(text, &URI.char_unreserved?/1),
         path =
           "/api/3/action/package_search?q=#{encoded}&rows=#{@dataset_page_size}&start=#{start}",
         {:ok, body} <- Http.get_json(client, path, nil, true, "aneel.R7") do
      Http.shaped(fun, fn -> DatasetPage.read(fun, body, start) end)
    end
  end

  defp check_page(_fun, page) when is_integer(page) and page >= 1 and page <= @max_page,
    do: {:ok, page}

  defp check_page(fun, _page) do
    {:error,
     Error.bad_argument(
       fun,
       "page",
       "aneel.R1",
       "#{fun}: page must be an integer from 1 to 1000000"
     )}
  end

  defp parse_query(fun, %DatasetSearchQuery{query: raw_query, page: raw_page}) do
    with {:ok, text} <- query_text_of(fun, raw_query),
         {:ok, page} <- if(is_nil(raw_page), do: {:ok, 1}, else: check_page(fun, raw_page)) do
      {:ok, {text, page}}
    end
  end

  defp parse_query(fun, _other) do
    {:error,
     Error.bad_argument(fun, "query", "aneel.R4", "#{fun}: query must be a DatasetSearchQuery")}
  end

  defp query_text_of(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(fun, "query", "aneel.R4", "#{fun}: query is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error, Error.bad_input(fun, "query", "aneel.R4", "#{fun}: query is not valid text")}

      true ->
        non_empty(fun, Text.trim(value))
    end
  end

  defp non_empty(fun, ""),
    do: {:error, Error.bad_argument(fun, "query", "aneel.R4", "#{fun}: query is empty")}

  defp non_empty(_fun, text), do: {:ok, text}
end
