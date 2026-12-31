# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.IbgeSidra.Path do
  @moduledoc false

  alias BrasilInterface.Apis.Error
  alias BrasilInterface.Apis.Text
  alias BrasilInterface.IbgeSidra.SidraClassificationFilter
  alias BrasilInterface.IbgeSidra.SidraQuery

  @fun "ibgeSidra.query"
  @max_classifications 10
  @filter_keys ["id", "categories"]
  @digits ~r/\A[0-9]+\z/
  @territory ~r/\A(?:all|[0-9]+(?:[,-][0-9]+)*)\z/
  @variable ~r/\A(?:all|allxp|[0-9]+(?:,[0-9]+)*)\z/
  @period ~r/\A(?:all|last|first|(?:last|first) [1-9][0-9]*|[0-9]+(?:[,-][0-9]+)*)\z/

  @spec build(term()) :: {:ok, String.t()} | {:error, Error.t()}
  def build(%SidraQuery{} = q) do
    with {:ok, base} <- base_path(q),
         {:ok, suffix} <- classification_path(q.classifications) do
      {:ok, base <> suffix}
    end
  end

  def build(_other) do
    {:error,
     Error.bad_argument(@fun, "query", "ibgeSidra.R1", "#{@fun}: query must be a SidraQuery")}
  end

  defp base_path(%SidraQuery{} = q) do
    with {:ok, table} <- check_text("table", q.table, @digits),
         {:ok, level} <- check_text("territoryLevel", q.territory_level, @digits),
         {:ok, territory} <- check_text("territory", q.territory, @territory),
         {:ok, variable} <- check_text("variable", q.variable, @variable),
         {:ok, period} <- check_text("period", q.period, @period) do
      encoded = String.replace(period, " ", "%20")
      {:ok, "/values/t/#{table}/n#{level}/#{territory}/v/#{variable}/p/#{encoded}"}
    end
  end

  defp classification_path(nil), do: {:ok, ""}

  defp classification_path(list) when is_list(list) do
    if length(list) > @max_classifications do
      {:error,
       Error.bad_argument(
         @fun,
         "classifications",
         "ibgeSidra.R2",
         "#{@fun}: classifications accepts at most #{@max_classifications} entries"
       )}
    else
      build_classification_suffix(list, "")
    end
  end

  defp classification_path(_other) do
    {:error,
     Error.bad_argument(
       @fun,
       "classifications",
       "ibgeSidra.R1",
       "#{@fun}: classifications must be a list"
     )}
  end

  defp build_classification_suffix([], acc), do: {:ok, acc}

  defp build_classification_suffix([item | rest], acc) do
    with {:ok, cid, cats} <- check_filter(item) do
      build_classification_suffix(rest, "#{acc}/c#{cid}/#{cats}")
    end
  end

  defp check_filter(%SidraClassificationFilter{id: id, categories: categories}) do
    with {:ok, cid} <- check_text("id", id, @digits),
         {:ok, cats} <- check_text("categories", categories, @territory) do
      {:ok, cid, cats}
    end
  end

  defp check_filter(map) when is_map(map) and not is_struct(map) do
    unknown =
      map
      |> Map.keys()
      |> Enum.find(&(&1 not in @filter_keys))

    case unknown do
      nil ->
        with {:ok, cid} <- check_text("id", Map.get(map, "id"), @digits),
             {:ok, cats} <- check_text("categories", Map.get(map, "categories"), @territory) do
          {:ok, cid, cats}
        end

      key ->
        {:error, Error.bad_argument(@fun, key, "C-OPT-1", "#{@fun}: unknown field #{key}")}
    end
  end

  defp check_filter(_other) do
    {:error,
     Error.bad_argument(
       @fun,
       "classifications",
       "ibgeSidra.R1",
       "#{@fun}: entry must be an object"
     )}
  end

  defp check_text(field, value, regex) do
    cond do
      not is_binary(value) or not String.valid?(value) ->
        {:error,
         Error.bad_argument(@fun, field, "ibgeSidra.R1", "#{@fun}: #{field} must be valid text")}

      Text.over_cap?(value) ->
        {:error,
         Error.bad_argument(
           @fun,
           field,
           "ibgeSidra.R1",
           "#{@fun}: #{field} is over 256 code points"
         )}

      true ->
        check_trimmed(field, Text.trim(value), regex)
    end
  end

  defp check_trimmed(field, "", _regex) do
    {:error, Error.bad_argument(@fun, field, "ibgeSidra.R1", "#{@fun}: #{field} is empty")}
  end

  defp check_trimmed(field, text, regex) do
    if Regex.match?(regex, text) do
      {:ok, text}
    else
      {:error,
       Error.bad_argument(
         @fun,
         field,
         "ibgeSidra.R2",
         "#{@fun}: #{field} has an invalid SIDRA value"
       )}
    end
  end
end
