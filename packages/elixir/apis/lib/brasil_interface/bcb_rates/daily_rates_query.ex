# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates.DailyRatesQuery do
  @moduledoc "Query parameters for `BrasilInterface.BcbRates.list_daily_rates/2`."

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.BcbRates.HomeLoanRatesQuery

  @iso_date_re ~r/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/

  @type t :: %__MODULE__{start_date: term(), segment: term(), modality: term(), page: term()}
  defstruct start_date: nil, segment: nil, modality: nil, page: nil

  @doc false
  @spec parse(String.t(), term()) ::
          {:ok, {String.t(), String.t() | nil, String.t() | nil, pos_integer()}}
          | {:error, Error.t()}
  def parse(fun, %__MODULE__{start_date: sd, segment: seg, modality: mod, page: page}) do
    with {:ok, start_date} <- HomeLoanRatesQuery.check_text(fun, "startDate", "bcbRates.R9", sd),
         :ok <- check_iso_date(fun, start_date),
         {:ok, segment} <-
           HomeLoanRatesQuery.check_optional_text(fun, "segment", "bcbRates.R9", seg),
         {:ok, modality} <-
           HomeLoanRatesQuery.check_optional_text(fun, "modality", "bcbRates.R2", mod),
         {:ok, page_num} <- HomeLoanRatesQuery.check_page(fun, page) do
      {:ok, {start_date, segment, modality, page_num}}
    end
  end

  def parse(fun, _other),
    do:
      {:error,
       Error.bad_argument(fun, "query", "bcbRates.R1", "#{fun}: query must be a DailyRatesQuery")}

  defp check_iso_date(fun, text) do
    if Regex.match?(@iso_date_re, text) and
         match?({:ok, %Date{year: year}} when year > 0, Date.from_iso8601(text)) do
      :ok
    else
      {:error,
       Error.bad_argument(
         fun,
         "startDate",
         "bcbRates.R9",
         "#{fun}: startDate must be a real YYYY-MM-DD"
       )}
    end
  end
end
