# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Ipeadata do
  @moduledoc """
  IPEADATA OData v4 client: series metadata and observations (`ipeadata.R1` to `R8`).
  No API key and no personal data.
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Ipeadata.SeriesMetadata
  alias BrasilInterface.Ipeadata.SeriesValue

  @base_url "https://www.ipeadata.gov.br"
  @api_prefix "/api/odata4"

  @doc "Metadata of one series by code, or `nil` when not found (`ipeadata.R3`, `R5`)."
  @spec get_metadata(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, SeriesMetadata.t() | nil} | {:error, Error.t()}
  def get_metadata(series_code, opts \\ []) do
    fun = "ipeadata.getMetadata"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, code} <- series_code_of(fun, series_code),
         {:ok, body} <-
           Http.get_json(
             client,
             "#{@api_prefix}/Metadados('#{literal(code)}')",
             nil,
             true,
             "ipeadata.R6"
           ) do
      Http.shaped(fun, fn -> one_metadata(fun, rows_of(fun, body)) end)
    end
  end

  @doc "Every observation of one series by code, in service order (`ipeadata.R4`, `R5`)."
  @spec get_values(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, [SeriesValue.t()]} | {:error, Error.t()}
  def get_values(series_code, opts \\ []) do
    fun = "ipeadata.getValues"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, code} <- series_code_of(fun, series_code),
         {:ok, body} <-
           Http.get_json(
             client,
             "#{@api_prefix}/ValoresSerie(SERCODIGO='#{literal(code)}')",
             nil,
             true,
             "ipeadata.R6"
           ) do
      Http.shaped(fun, fn ->
        Shape.list(rows_of(fun, body), fun, &SeriesValue.read(fun, &1))
      end)
    end
  end

  defp one_metadata(_fun, []), do: nil
  defp one_metadata(fun, [row]), do: SeriesMetadata.read(fun, Shape.object(fun, row))
  defp one_metadata(fun, _other), do: raise(Shape.mismatch(fun))

  defp series_code_of(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(
           fun,
           "seriesCode",
           "ipeadata.R1",
           "#{fun}: seriesCode is over 256 code points"
         )}

      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_input(fun, "seriesCode", "ipeadata.R1", "#{fun}: seriesCode is not valid text")}

      true ->
        case Text.trim(value) do
          "" ->
            {:error,
             Error.bad_argument(fun, "seriesCode", "ipeadata.R1", "#{fun}: seriesCode is empty")}

          text ->
            {:ok, text}
        end
    end
  end

  defp literal(code) do
    code
    |> String.replace("'", "''")
    |> URI.encode(&URI.char_unreserved?/1)
  end

  defp rows_of(fun, body) do
    obj = Shape.object(fun, body)
    expect_list(fun, Map.get(obj, "value"))
  end

  defp expect_list(_fun, list) when is_list(list), do: list
  defp expect_list(fun, _other), do: raise(Shape.mismatch(fun))
end
