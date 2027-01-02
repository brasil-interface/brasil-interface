# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.BcbRates do
  @moduledoc """
  Banco Central Olinda `taxaJuros` v2 interest rates (`bcbRates.R1` to `R11`).

  Rates are historical weighted-average effective rates per institution (including taxes and fees),
  not a credit offer to a customer. No key. `base_url`, `timeout` (milliseconds) and `user_agent`
  are the client options (C-NET-5).
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.BcbRates.DailyPeriod
  alias BrasilInterface.BcbRates.DailyRatePage
  alias BrasilInterface.BcbRates.DailyRatesQuery
  alias BrasilInterface.BcbRates.HomeLoanRatePage
  alias BrasilInterface.BcbRates.HomeLoanRatesQuery

  @fn_home "bcbRates.listHomeLoanRates"
  @fn_daily "bcbRates.listDailyRates"
  @fn_periods "bcbRates.listDailyPeriods"
  @base_url "https://olinda.bcb.gov.br"
  @home_resource "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosMensalPorMes"
  @daily_resource "/olinda/servico/taxaJuros/versao/v2/odata/TaxasJurosDiariaPorInicioPeriodo"
  @periods_resource "/olinda/servico/taxaJuros/versao/v2/odata/ConsultaDatas"
  @page_size 100

  @doc "Lists one page of up to 100 monthly home-loan average rates (`tipoModalidade = 'M'`)."
  @spec list_home_loan_rates(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, HomeLoanRatePage.t()} | {:error, Error.t()}
  def list_home_loan_rates(query, opts \\ []) do
    with {:ok, client} <- Http.client(@fn_home, @base_url, opts),
         {:ok, {ym, mod, page}} <- HomeLoanRatesQuery.parse(@fn_home, query),
         {:ok, body} <- Http.get_json(client, home_path(ym, mod, page), nil, true, "bcbRates.R6") do
      Http.shaped(@fn_home, fn -> HomeLoanRatePage.from_body(@fn_home, body) end)
    end
  end

  @doc "Like `list_home_loan_rates/2`, raising on error."
  @spec list_home_loan_rates!(term(), [BrasilInterface.Apis.option()] | nil) ::
          HomeLoanRatePage.t()
  def list_home_loan_rates!(query, opts \\ []) do
    query
    |> list_home_loan_rates(opts)
    |> Error.unwrap!()
  end

  @doc "Lists one page of up to 100 daily average interest rates (`tipoModalidade = 'D'`)."
  @spec list_daily_rates(term(), [BrasilInterface.Apis.option()] | nil) ::
          {:ok, DailyRatePage.t()} | {:error, Error.t()}
  def list_daily_rates(query, opts \\ []) do
    with {:ok, client} <- Http.client(@fn_daily, @base_url, opts),
         {:ok, {sd, seg, mod, page}} <- DailyRatesQuery.parse(@fn_daily, query),
         {:ok, body} <-
           Http.get_json(client, daily_path(sd, seg, mod, page), nil, true, "bcbRates.R6") do
      Http.shaped(@fn_daily, fn -> DailyRatePage.from_body(@fn_daily, body) end)
    end
  end

  @doc "Like `list_daily_rates/2`, raising on error."
  @spec list_daily_rates!(term(), [BrasilInterface.Apis.option()] | nil) :: DailyRatePage.t()
  def list_daily_rates!(query, opts \\ []) do
    query
    |> list_daily_rates(opts)
    |> Error.unwrap!()
  end

  @doc "Lists available daily periods from `ConsultaDatas` (newest first)."
  @spec list_daily_periods([BrasilInterface.Apis.option()] | nil) ::
          {:ok, [DailyPeriod.t()]} | {:error, Error.t()}
  def list_daily_periods(opts \\ []) do
    path =
      "#{@periods_resource}?$filter=tipoModalidade%20eq%20%27D%27&$orderby=inicioPeriodo%20desc&$format=json"

    with {:ok, client} <- Http.client(@fn_periods, @base_url, opts),
         {:ok, body} <- Http.get_json(client, path, nil, true, "bcbRates.R6") do
      Http.shaped(@fn_periods, fn -> DailyPeriod.list_from_body(@fn_periods, body) end)
    end
  end

  @doc "Like `list_daily_periods/1`, raising on error."
  @spec list_daily_periods!([BrasilInterface.Apis.option()] | nil) :: [DailyPeriod.t()]
  def list_daily_periods!(opts \\ []) do
    opts
    |> list_daily_periods()
    |> Error.unwrap!()
  end

  defp odata_literal(value) do
    value
    |> String.replace("'", "''")
    |> URI.encode(&URI.char_unreserved?/1)
  end

  defp maybe_and(filter, _key, nil), do: filter

  defp maybe_and(filter, key, value),
    do: "#{filter}%20and%20#{key}%20eq%20%27#{odata_literal(value)}%27"

  defp home_path(ym, mod, page) do
    filter = maybe_and("anoMes%20eq%20%27#{odata_literal(ym)}%27", "Modalidade", mod)

    "#{@home_resource}?$filter=#{filter}&$top=#{@page_size + 1}&$skip=#{(page - 1) * @page_size}&$format=json"
  end

  defp daily_path(sd, seg, mod, page) do
    filter =
      "InicioPeriodo%20eq%20%27#{odata_literal(sd)}%27"
      |> maybe_and("Segmento", seg)
      |> maybe_and("Modalidade", mod)

    "#{@daily_resource}?$filter=#{filter}&$top=#{@page_size + 1}&$skip=#{(page - 1) * @page_size}&$format=json"
  end
end
