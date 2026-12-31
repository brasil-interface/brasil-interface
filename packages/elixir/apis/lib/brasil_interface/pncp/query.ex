# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Pncp.Query do
  @moduledoc false

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.IsoDate
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Pncp.TenderQuery

  @modality_max 9999
  @whole_max 9_007_199_254_740_991
  @iso_date ~r/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/
  @cnpj_digits ~r/\A[0-9A-Za-z]{12}[0-9]{2}\z/

  @doc false
  @spec parse(String.t(), term()) ::
          {:ok, {String.t(), String.t(), pos_integer(), pos_integer()}} | {:error, Error.t()}
  def parse(fun, %TenderQuery{} = q) do
    with {:ok, s_day} <- parse_date(fun, "startDate", q.start_date),
         {:ok, e_day} <- parse_date(fun, "endDate", q.end_date),
         {:ok, modality} <- parse_int(fun, "modality", q.modality, @modality_max),
         {:ok, page} <- parse_page(fun, q.page),
         :ok <- check_order(fun, s_day, e_day) do
      {:ok, {compact(q.start_date), compact(q.end_date), modality, page}}
    end
  end

  def parse(fun, _other),
    do: {:error, Error.bad_argument(fun, "query", "pncp.R2", "query must be a TenderQuery")}

  @doc false
  @spec cnpj(String.t(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def cnpj(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error, Error.bad_argument(fun, "cnpj", "pncp.R5", "cnpj is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error, Error.bad_input(fun, "cnpj", "pncp.R5", "cnpj is not valid text")}

      true ->
        digits =
          value
          |> Text.trim()
          |> String.replace(["/", ".", "-", " "], "")

        if Regex.match?(@cnpj_digits, digits),
          do: {:ok, String.upcase(digits)},
          else:
            {:error,
             Error.bad_argument(
               fun,
               "cnpj",
               "pncp.R5",
               "cnpj must be 12 alphanumeric characters and 2 digits"
             )}
    end
  end

  defp parse_date(fun, field, value) when not is_binary(value),
    do: {:error, Error.bad_argument(fun, field, "pncp.R2", "#{field} must be a string")}

  defp parse_date(fun, field, value) do
    with true <- Regex.match?(@iso_date, value),
         day when is_integer(day) <- IsoDate.parse_day(value) do
      {:ok, day}
    else
      _other -> {:error, Error.bad_input(fun, field, "pncp.R2", "#{field} is not an ISO date")}
    end
  end

  defp parse_int(_fun, _field, value, max) when is_integer(value) and value >= 1 and value <= max,
    do: {:ok, value}

  defp parse_int(fun, field, _value, max),
    do: {:error, Error.bad_argument(fun, field, "pncp.R2", "#{field} must be in [1, #{max}]")}

  defp parse_page(_fun, nil), do: {:ok, 1}
  defp parse_page(fun, value), do: parse_int(fun, "page", value, @whole_max)

  defp check_order(_fun, s_day, e_day) when s_day <= e_day, do: :ok

  defp check_order(fun, _s_day, _e_day),
    do: {:error, Error.bad_argument(fun, "endDate", "pncp.R2", "endDate must be >= startDate")}

  defp compact(date), do: String.replace(date, "-", "")
end
