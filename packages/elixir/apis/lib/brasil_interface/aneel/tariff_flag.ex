# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Aneel.TariffFlag do
  @moduledoc "One activated electricity tariff flag record (aneel.R3)."

  alias BrasilInterface.Aneel.TariffFlagPage
  alias BrasilInterface.Apis.IsoDate
  alias BrasilInterface.Apis.Shape

  defstruct [:id, :generated_date, :competence_date, :flag_name, :additional_value]

  @type t :: %__MODULE__{
          id: integer(),
          generated_date: String.t(),
          competence_date: String.t(),
          flag_name: String.t(),
          additional_value: String.t()
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) when is_map(raw) do
    id = TariffFlagPage.read_int(fun, raw, "_id")
    generated_date = Shape.text(fun, raw, "DatGeracaoConjuntoDados")
    competence_date = Shape.text(fun, raw, "DatCompetencia")

    if IsoDate.parse_day(generated_date) == nil or IsoDate.parse_day(competence_date) == nil,
      do: raise(Shape.mismatch(fun))

    %__MODULE__{
      id: id,
      generated_date: generated_date,
      competence_date: competence_date,
      flag_name: Shape.text(fun, raw, "NomBandeiraAcionada"),
      additional_value: Shape.text(fun, raw, "VlrAdicionalBandeira")
    }
  end

  def read(fun, _raw), do: raise(Shape.mismatch(fun))
end
