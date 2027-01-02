# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Ipeadata.SeriesMetadata do
  @moduledoc "Metadata record of one IPEADATA series (ipeadata.R3)."

  alias BrasilInterface.Apis.Shape

  @int32_min -2_147_483_648
  @int32_max 2_147_483_647

  defstruct [
    :code,
    :name,
    :comment,
    :updated_at,
    :base,
    :source_acronym,
    :source_name,
    :source_url,
    :frequency,
    :unit,
    :multiplier,
    :status,
    :theme_code,
    :country_code,
    :numeric
  ]

  @type t :: %__MODULE__{
          code: String.t(),
          name: String.t() | nil,
          comment: String.t() | nil,
          updated_at: String.t() | nil,
          base: String.t() | nil,
          source_acronym: String.t() | nil,
          source_name: String.t() | nil,
          source_url: String.t() | nil,
          frequency: String.t() | nil,
          unit: String.t() | nil,
          multiplier: String.t() | nil,
          status: String.t() | nil,
          theme_code: integer(),
          country_code: String.t() | nil,
          numeric: boolean() | nil
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    %__MODULE__{
      code: Shape.text(fun, raw, "SERCODIGO"),
      name: Shape.optional_text(fun, raw, "SERNOME"),
      comment: Shape.optional_text(fun, raw, "SERCOMENTARIO"),
      updated_at: Shape.optional_text(fun, raw, "SERATUALIZACAO"),
      base: Shape.optional_text(fun, raw, "BASNOME"),
      source_acronym: Shape.optional_text(fun, raw, "FNTSIGLA"),
      source_name: Shape.optional_text(fun, raw, "FNTNOME"),
      source_url: Shape.optional_text(fun, raw, "FNTURL"),
      frequency: Shape.optional_text(fun, raw, "PERNOME"),
      unit: Shape.optional_text(fun, raw, "UNINOME"),
      multiplier: Shape.optional_text(fun, raw, "MULNOME"),
      status: Shape.optional_text(fun, raw, "SERSTATUS"),
      theme_code: req_int32(fun, raw, "TEMCODIGO"),
      country_code: Shape.optional_text(fun, raw, "PAICODIGO"),
      numeric: optional_bool(fun, raw, "SERNUMERICA")
    }
  end

  defp req_int32(fun, raw, key) do
    text = Shape.decimal(fun, raw, key)

    if Regex.match?(~r/\A(?:0|-?[1-9][0-9]*)\z/, text) do
      n = String.to_integer(text)
      if n >= @int32_min and n <= @int32_max, do: n, else: raise(Shape.mismatch(fun))
    else
      raise Shape.mismatch(fun)
    end
  end

  defp optional_bool(fun, raw, key) do
    case Map.fetch(raw, key) do
      {:ok, nil} -> nil
      {:ok, value} when is_boolean(value) -> value
      _other -> raise Shape.mismatch(fun)
    end
  end
end
