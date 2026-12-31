# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel.DatasetSummary do
  @moduledoc "One public ANEEL dataset summary (aneel.R6)."

  alias BrasilInterface.Aneel.TariffFlagPage
  alias BrasilInterface.Apis.Shape

  defstruct [
    :id,
    :name,
    :title,
    :notes,
    :organization,
    :resource_count,
    :modified_at,
    :license_title
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          name: String.t(),
          title: String.t(),
          notes: String.t() | nil,
          organization: String.t() | nil,
          resource_count: integer(),
          modified_at: String.t() | nil,
          license_title: String.t() | nil
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) when is_map(raw) do
    %__MODULE__{
      id: Shape.text(fun, raw, "id"),
      name: Shape.text(fun, raw, "name"),
      title: Shape.text(fun, raw, "title"),
      notes: opt_text(fun, raw, "notes"),
      organization: org_title(fun, raw),
      resource_count: TariffFlagPage.read_int(fun, raw, "num_resources"),
      modified_at: opt_text(fun, raw, "metadata_modified"),
      license_title: opt_text(fun, raw, "license_title")
    }
  end

  def read(fun, _raw), do: raise(Shape.mismatch(fun))

  defp opt_text(fun, raw, key) do
    case Map.fetch(raw, key) do
      {:ok, nil} -> nil
      {:ok, value} when is_binary(value) -> value
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp org_title(fun, raw) do
    case Map.fetch(raw, "organization") do
      {:ok, nil} -> nil
      {:ok, org} when is_map(org) -> opt_text(fun, org, "title")
      _other -> raise Shape.mismatch(fun)
    end
  end
end
