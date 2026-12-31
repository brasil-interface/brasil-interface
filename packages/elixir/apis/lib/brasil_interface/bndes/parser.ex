# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Bndes.Parser do
  @moduledoc false

  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Bndes.Dataset
  alias BrasilInterface.Bndes.DatasetPage
  alias BrasilInterface.Bndes.DatasetResource
  alias BrasilInterface.Bndes.DatasetSummary

  @max_whole 9_007_199_254_740_991

  @spec parse_page(String.t(), term(), non_neg_integer()) :: DatasetPage.t()
  def parse_page(fun, body, start) do
    result = envelope(fun, body)
    count = whole(fun, result, "count")

    items =
      result
      |> Map.get("results")
      |> Shape.list(fun, &summary_of(fun, &1))

    %DatasetPage{items: items, has_more: start + length(items) < count}
  end

  @spec parse_dataset(String.t(), term()) :: Dataset.t()
  def parse_dataset(fun, body) do
    result = envelope(fun, body)

    tags =
      result
      |> Map.get("tags")
      |> Shape.list(fun, fn t -> req_str(fun, Shape.object(fun, t), "name") end)

    resources =
      result
      |> Map.get("resources")
      |> Shape.list(fun, &resource_of(fun, &1))

    %Dataset{
      id: req_str(fun, result, "id"),
      name: req_str(fun, result, "name"),
      title: req_str(fun, result, "title"),
      notes: opt_str(fun, result, "notes"),
      link: opt_str(fun, result, "url", true),
      organization: org_title(fun, result),
      license_title: opt_str(fun, result, "license_title"),
      modified_at: opt_str(fun, result, "metadata_modified"),
      tags: tags,
      resources: resources
    }
  end

  defp envelope(fun, body) do
    obj = Shape.object(fun, body)
    if Map.get(obj, "success") != true, do: raise(Shape.mismatch(fun))
    Shape.object(fun, Map.get(obj, "result"))
  end

  defp req_str(fun, obj, key) do
    case Map.fetch(obj, key) do
      {:ok, v} when is_binary(v) -> v
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp opt_str(fun, obj, key, blank_none \\ false) do
    case Map.fetch(obj, key) do
      {:ok, nil} -> nil
      {:ok, ""} when blank_none -> nil
      {:ok, v} when is_binary(v) -> v
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp whole(fun, obj, key) do
    case Map.fetch(obj, key) do
      {:ok, v} when is_integer(v) and v >= 0 and v <= @max_whole -> v
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp opt_whole(fun, obj, key) do
    case Map.fetch(obj, key) do
      {:ok, nil} -> nil
      {:ok, v} when is_integer(v) and v >= 0 and v <= @max_whole -> v
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp org_title(fun, obj) do
    case Map.fetch(obj, "organization") do
      {:ok, nil} -> nil
      {:ok, org} when is_map(org) -> req_str(fun, org, "title")
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp summary_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %DatasetSummary{
      id: req_str(fun, obj, "id"),
      name: req_str(fun, obj, "name"),
      title: req_str(fun, obj, "title"),
      notes: opt_str(fun, obj, "notes"),
      link: opt_str(fun, obj, "url", true),
      organization: org_title(fun, obj),
      modified_at: opt_str(fun, obj, "metadata_modified"),
      resource_count: whole(fun, obj, "num_resources")
    }
  end

  defp resource_of(fun, raw) do
    obj = Shape.object(fun, raw)

    %DatasetResource{
      id: req_str(fun, obj, "id"),
      name: req_str(fun, obj, "name"),
      format: req_str(fun, obj, "format"),
      resource_link: opt_str(fun, obj, "url", true),
      description: opt_str(fun, obj, "description"),
      size: opt_whole(fun, obj, "size"),
      last_modified: opt_str(fun, obj, "last_modified")
    }
  end
end
