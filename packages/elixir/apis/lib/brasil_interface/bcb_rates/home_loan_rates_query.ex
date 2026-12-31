# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.HomeLoanRatesQuery do
  @moduledoc "Query parameters for `BrasilInterface.BcbRates.list_home_loan_rates/2`."

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Text

  @max_page 10_000_000
  @year_month_re ~r/^[0-9]{4}-(0[1-9]|1[0-2])$/

  @type t :: %__MODULE__{year_month: term(), modality: term(), page: term()}
  defstruct year_month: nil, modality: nil, page: nil

  @doc false
  @spec parse(String.t(), term()) ::
          {:ok, {String.t(), String.t() | nil, pos_integer()}} | {:error, Error.t()}
  def parse(fun, %__MODULE__{year_month: ym, modality: mod, page: page}) do
    with {:ok, year_month} <- check_text(fun, "yearMonth", "bcbRates.R1", ym),
         :ok <- check_year_month(fun, year_month),
         {:ok, modality} <- check_optional_text(fun, "modality", "bcbRates.R2", mod),
         {:ok, page_num} <- check_page(fun, page) do
      {:ok, {year_month, modality, page_num}}
    end
  end

  def parse(fun, _other),
    do:
      {:error,
       Error.bad_argument(
         fun,
         "query",
         "bcbRates.R1",
         "#{fun}: query must be a HomeLoanRatesQuery"
       )}

  @doc false
  @spec check_optional_text(String.t(), String.t(), String.t(), term()) ::
          {:ok, String.t() | nil} | {:error, Error.t()}
  def check_optional_text(_fun, _field, _rule, nil), do: {:ok, nil}
  def check_optional_text(fun, field, rule, value), do: check_text(fun, field, rule, value)

  @doc false
  @spec check_text(String.t(), String.t(), String.t(), term()) ::
          {:ok, String.t()} | {:error, Error.t()}
  def check_text(fun, field, rule, value) do
    cond do
      Text.over_cap?(value) ->
        {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error, Error.bad_input(fun, field, rule, "#{fun}: #{field} is not valid text")}

      true ->
        case Text.trim(value) do
          "" -> {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} is empty")}
          trimmed -> {:ok, trimmed}
        end
    end
  end

  defp check_year_month(fun, ym) do
    if Regex.match?(@year_month_re, ym),
      do: :ok,
      else:
        {:error,
         Error.bad_argument(
           fun,
           "yearMonth",
           "bcbRates.R1",
           "#{fun}: yearMonth must match YYYY-MM"
         )}
  end

  @doc false
  @spec check_page(String.t(), term()) :: {:ok, pos_integer()} | {:error, Error.t()}
  def check_page(_fun, nil), do: {:ok, 1}

  def check_page(_fun, page) when is_integer(page) and page >= 1 and page <= @max_page,
    do: {:ok, page}

  def check_page(fun, _other),
    do:
      {:error,
       Error.bad_argument(
         fun,
         "page",
         "bcbRates.R3",
         "#{fun}: page must be between 1 and #{@max_page}"
       )}
end
