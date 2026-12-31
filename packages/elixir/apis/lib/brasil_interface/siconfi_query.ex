# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Siconfi.RreoQuery do
  @moduledoc "Input record for `/rreo` (siconfi.R4, siconfi.R7)."
  defstruct [:year, :period, :entity_code, :statement_type, :annex]

  @type t :: %__MODULE__{
          year: term(),
          period: term(),
          entity_code: term(),
          statement_type: atom() | String.t() | nil,
          annex: String.t() | nil
        }
end

defmodule BrasilInterface.Siconfi.RgfQuery do
  @moduledoc "Input record for `/rgf` (siconfi.R5, siconfi.R7)."
  defstruct [:year, :period, :entity_code, :power, :periodicity, :statement_type, :annex]

  @type t :: %__MODULE__{
          year: term(),
          period: term(),
          entity_code: term(),
          power: term(),
          periodicity: atom() | String.t() | nil,
          statement_type: atom() | String.t() | nil,
          annex: String.t() | nil
        }
end

defmodule BrasilInterface.Siconfi.DcaQuery do
  @moduledoc "Input record for `/dca` (siconfi.R6, siconfi.R7)."
  defstruct [:year, :entity_code, :annex]

  @type t :: %__MODULE__{
          year: term(),
          entity_code: term(),
          annex: String.t() | nil
        }
end

defmodule BrasilInterface.Siconfi.Query do
  @moduledoc false
  # Query validation and URL encoding for SICONFI report endpoints.

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.Siconfi.DcaQuery
  alias BrasilInterface.Siconfi.RgfQuery
  alias BrasilInterface.Siconfi.RreoQuery

  @prefix "/ords/siconfi/tt"
  @year_min 1
  @year_max 9999
  @entity_min 1
  @entity_max 9_999_999
  @powers ~w(E L J M D)
  @rreo_statements %{
    :standard => "RREO",
    :simplified => "RREO Simplificado",
    "standard" => "RREO",
    "simplified" => "RREO Simplificado"
  }
  @rgf_statements %{
    :standard => "RGF",
    :simplified => "RGF Simplificado",
    "standard" => "RGF",
    "simplified" => "RGF Simplificado"
  }
  @periodicities %{
    :quadrimestral => "Q",
    :semestral => "S",
    "quadrimestral" => "Q",
    "semestral" => "S"
  }

  @spec rreo_path(String.t(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def rreo_path(fun, %RreoQuery{} = q) do
    with {:ok, y} <- whole(fun, "year", "siconfi.R4", q.year, @year_min, @year_max),
         {:ok, p} <- whole(fun, "period", "siconfi.R4", q.period, 1, 6),
         {:ok, e} <-
           whole(fun, "entityCode", "siconfi.R4", q.entity_code, @entity_min, @entity_max),
         {:ok, stmt} <-
           choice(
             fun,
             "statementType",
             "siconfi.R4",
             q.statement_type || :standard,
             @rreo_statements
           ),
         {:ok, annex} <- annex(fun, q.annex) do
      base =
        "#{@prefix}/rreo?an_exercicio=#{y}&nr_periodo=#{p}&co_tipo_demonstrativo=#{encode(stmt)}&id_ente=#{e}"

      {:ok, append_annex(base, annex)}
    end
  end

  def rreo_path(fun, _other),
    do:
      {:error,
       Error.bad_argument(fun, "query", "siconfi.R4", "#{fun}: query must be a RreoQuery")}

  @spec rgf_path(String.t(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def rgf_path(fun, %RgfQuery{} = q) do
    with {:ok, per} <-
           choice(
             fun,
             "periodicity",
             "siconfi.R5",
             q.periodicity || :quadrimestral,
             @periodicities
           ),
         {:ok, y, p, e, pw} <- rgf_args(fun, q, per),
         {:ok, stmt} <-
           choice(
             fun,
             "statementType",
             "siconfi.R5",
             q.statement_type || :standard,
             @rgf_statements
           ),
         {:ok, annex} <- annex(fun, q.annex) do
      base =
        "#{@prefix}/rgf?an_exercicio=#{y}&in_periodicidade=#{per}&nr_periodo=#{p}" <>
          "&co_tipo_demonstrativo=#{encode(stmt)}&co_poder=#{pw}&id_ente=#{e}"

      {:ok, append_annex(base, annex)}
    end
  end

  def rgf_path(fun, _other),
    do:
      {:error, Error.bad_argument(fun, "query", "siconfi.R5", "#{fun}: query must be a RgfQuery")}

  @spec dca_path(String.t(), term()) :: {:ok, String.t()} | {:error, Error.t()}
  def dca_path(fun, %DcaQuery{} = q) do
    with {:ok, y} <- whole(fun, "year", "siconfi.R6", q.year, @year_min, @year_max),
         {:ok, e} <-
           whole(fun, "entityCode", "siconfi.R6", q.entity_code, @entity_min, @entity_max),
         {:ok, annex} <- annex(fun, q.annex) do
      {:ok, append_annex("#{@prefix}/dca?an_exercicio=#{y}&id_ente=#{e}", annex)}
    end
  end

  def dca_path(fun, _other),
    do:
      {:error, Error.bad_argument(fun, "query", "siconfi.R6", "#{fun}: query must be a DcaQuery")}

  defp rgf_args(fun, q, per) do
    p_max = if per == "Q", do: 3, else: 2

    with {:ok, y} <- whole(fun, "year", "siconfi.R5", q.year, @year_min, @year_max),
         {:ok, p} <- whole(fun, "period", "siconfi.R5", q.period, 1, p_max),
         {:ok, e} <-
           whole(fun, "entityCode", "siconfi.R5", q.entity_code, @entity_min, @entity_max),
         {:ok, pw} <- power(fun, q.power) do
      {:ok, y, p, e, pw}
    end
  end

  defp encode(value), do: URI.encode(value, &URI.char_unreserved?/1)
  defp append_annex(base, nil), do: base
  defp append_annex(base, annex), do: "#{base}&no_anexo=#{encode(annex)}"

  defp choice(fun, field, rule, value, allowed) do
    case Map.fetch(allowed, value) do
      {:ok, mapped} -> {:ok, mapped}
      :error -> {:error, Error.bad_argument(fun, field, rule, "#{fun}: invalid #{field}")}
    end
  end

  defp whole(_fun, _field, _rule, value, lo, hi)
       when is_integer(value) and value >= lo and value <= hi,
       do: {:ok, value}

  defp whole(fun, field, rule, value, _lo, _hi) when is_integer(value),
    do: {:error, Error.bad_argument(fun, field, rule, "#{fun}: #{field} out of range")}

  defp whole(fun, field, rule, _value, _lo, _hi),
    do: {:error, Error.bad_input(fun, field, rule, "#{fun}: #{field} must be an integer")}

  defp power(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(fun, "power", "siconfi.R5", "#{fun}: power is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_argument(fun, "power", "siconfi.R5", "#{fun}: power is not valid text")}

      true ->
        trimmed = Text.trim(value)
        up = String.upcase(trimmed, :ascii)

        if up in @powers,
          do: {:ok, up},
          else:
            {:error,
             Error.bad_argument(
               fun,
               "power",
               "siconfi.R5",
               "#{fun}: power must be E, L, J, M or D"
             )}
    end
  end

  defp annex(_fun, nil), do: {:ok, nil}

  defp annex(fun, value) do
    cond do
      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(fun, "annex", "siconfi.R7", "#{fun}: annex is over 256 code points")}

      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_argument(fun, "annex", "siconfi.R7", "#{fun}: annex must be valid text")}

      true ->
        case Text.trim(value) do
          "" -> {:error, Error.bad_argument(fun, "annex", "siconfi.R7", "#{fun}: annex is empty")}
          trimmed -> {:ok, trimmed}
        end
    end
  end
end
