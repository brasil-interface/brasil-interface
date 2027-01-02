# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.TceSp do
  @moduledoc """
  TCE-SP Transparência API: municipalities and monthly revenues (`tceSp.R1` to `tceSp.R8`).

  Municipal expenses are excluded (`PESSOA FÍSICA` PII and size; DEC-680). Monetary `amount`
  (`vl_arrecadacao`) stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric
  conversion (DEC-681).
  """

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Http
  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Apis.Text

  defmodule TceSpMunicipality do
    @moduledoc "A São Paulo municipality audited by TCE-SP (`tceSp.R3`)."
    @enforce_keys [:slug, :name]
    defstruct [:slug, :name]

    @type t :: %__MODULE__{slug: String.t(), name: String.t()}
  end

  defmodule RevenueQuery do
    @moduledoc "Input record for `list_revenues/2` (`tceSp.R2`, DEC-682)."
    @enforce_keys [:municipality, :year, :month]
    defstruct [:municipality, :year, :month]

    @type t :: %__MODULE__{municipality: term(), year: term(), month: term()}
  end

  defmodule Revenue do
    @moduledoc """
    One monthly municipal revenue row from TCE-SP (`tceSp.R4`).

    `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion
    (DEC-681).
    """
    @enforce_keys [:agency, :month, :source, :application, :heading, :subheading, :amount]
    defstruct [:agency, :month, :source, :application, :heading, :subheading, :amount]

    @type t :: %__MODULE__{
            agency: String.t(),
            month: String.t(),
            source: String.t(),
            application: String.t(),
            heading: String.t(),
            subheading: String.t(),
            amount: String.t()
          }
  end

  @base_url "https://transparencia.tce.sp.gov.br"
  @rule_query "tceSp.R2"
  @slug_re ~r/\A[a-z0-9]+(-[a-z0-9]+)*\z/
  @year_min 2014
  @year_max 2100
  @month_min 1
  @month_max 12

  @typedoc "A client option shared by every network function (C-NET-5)."
  @type option :: {:base_url, String.t()} | {:timeout, number()} | {:user_agent, String.t()}

  @doc "Lists São Paulo municipalities audited by TCE-SP, sorted ascending by `slug`."
  @spec list_municipalities([option()] | nil) ::
          {:ok, [TceSpMunicipality.t()]} | {:error, Error.t()}
  def list_municipalities(opts \\ []) do
    fun = "tceSp.listMunicipalities"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, body} <- Http.get_json(client, "/api/json/municipios") do
      Http.shaped(fun, fn ->
        body
        |> Shape.list(fun, &municipality(fun, &1))
        |> Enum.sort_by(& &1.slug)
      end)
    end
  end

  @doc """
  Lists monthly revenues for a TCE-SP municipality in server order.

  `amount` stays verbatim in Brazilian format (e.g. `"3.792,38"`), without numeric conversion.
  """
  @spec list_revenues(RevenueQuery.t(), [option()] | nil) ::
          {:ok, [Revenue.t()]} | {:error, Error.t()}
  def list_revenues(query, opts \\ []) do
    fun = "tceSp.listRevenues"

    with {:ok, client} <- Http.client(fun, @base_url, opts),
         {:ok, {slug, year, month}} <- validate_query(fun, query),
         {:ok, body} <- Http.get_json(client, "/api/json/receitas/#{slug}/#{year}/#{month}") do
      Http.shaped(fun, fn -> Shape.list(body, fun, &revenue(fun, &1)) end)
    end
  end

  defp validate_query(fun, %RevenueQuery{} = q) do
    with {:ok, slug} <- validate_municipality(fun, q.municipality),
         {:ok, year} <- validate_int(fun, q.year, "year", @year_min, @year_max),
         {:ok, month} <- validate_int(fun, q.month, "month", @month_min, @month_max) do
      {:ok, {slug, year, month}}
    end
  end

  defp validate_query(fun, _other), do: bad_query(fun, "query", "query must be a RevenueQuery")

  defp validate_municipality(fun, raw) when is_binary(raw) do
    if Text.over_cap?(raw) do
      bad_query(fun, "municipality", "municipality exceeds 256 code points")
    else
      slug =
        raw
        |> Text.trim()
        |> String.downcase(:ascii)

      if Regex.match?(@slug_re, slug),
        do: {:ok, slug},
        else: bad_query(fun, "municipality", "municipality must match ^[a-z0-9]+(-[a-z0-9]+)*$")
    end
  end

  defp validate_municipality(fun, _other),
    do: bad_query(fun, "municipality", "municipality must be a string")

  defp validate_int(_fun, value, _field, lo, hi)
       when is_integer(value) and value >= lo and value <= hi,
       do: {:ok, value}

  defp validate_int(fun, value, field, lo, hi) when is_integer(value),
    do: bad_query(fun, field, "#{field} must be between #{lo} and #{hi}")

  defp validate_int(fun, _value, field, _lo, _hi),
    do: bad_query(fun, field, "#{field} must be an integer")

  defp bad_query(fun, field, message),
    do: {:error, Error.bad_argument(fun, field, @rule_query, "#{fun}: #{message}")}

  defp municipality(fun, map) do
    %TceSpMunicipality{
      slug: Shape.text(fun, map, "municipio"),
      name: Shape.text(fun, map, "municipio_extenso")
    }
  end

  defp revenue(fun, map) do
    %Revenue{
      agency: Shape.text(fun, map, "orgao"),
      month: Shape.text(fun, map, "mes"),
      source: Shape.text(fun, map, "ds_fonte_recurso"),
      application: Shape.text(fun, map, "ds_cd_aplicacao_fixo"),
      heading: Shape.text(fun, map, "ds_alinea"),
      subheading: Shape.text(fun, map, "ds_subalinea"),
      amount: Shape.text(fun, map, "vl_arrecadacao")
    }
  end
end
