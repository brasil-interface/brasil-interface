# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Senado.Matter do
  @moduledoc "Identification and basic details of a legislative matter (senado.R7)."

  alias BrasilInterface.Apis.IsoDate
  alias BrasilInterface.Apis.Shape

  defstruct [
    :code,
    :identification,
    :subtype,
    :subtype_description,
    :number,
    :year,
    :in_progress,
    :summary,
    :author,
    :presented_on
  ]

  @type t :: %__MODULE__{
          code: String.t(),
          identification: String.t(),
          subtype: String.t(),
          subtype_description: String.t(),
          number: String.t(),
          year: String.t(),
          in_progress: boolean(),
          summary: String.t() | nil,
          author: String.t() | nil,
          presented_on: String.t() | nil
        }

  @spec read(String.t(), term()) :: t()
  def read(fun, raw) do
    m = Shape.object(fun, raw)
    im = Shape.object(fun, Map.get(m, "IdentificacaoMateria"))

    db =
      case Map.get(m, "DadosBasicosMateria") do
        nil -> %{}
        other -> Shape.object(fun, other)
      end

    in_progress =
      case req_str(fun, im, "IndicadorTramitando") do
        "Sim" -> true
        "Não" -> false
        _other -> raise Shape.mismatch(fun)
      end

    %__MODULE__{
      code: req_str(fun, im, "CodigoMateria"),
      identification: req_str(fun, im, "DescricaoIdentificacaoMateria"),
      subtype: req_str(fun, im, "SiglaSubtipoMateria"),
      subtype_description: req_str(fun, im, "DescricaoSubtipoMateria"),
      number: req_str(fun, im, "NumeroMateria"),
      year: req_str(fun, im, "AnoMateria"),
      in_progress: in_progress,
      summary: opt_str(fun, db, "EmentaMateria"),
      author: opt_str(fun, db, "Autor"),
      presented_on: opt_date(fun, db, "DataApresentacao")
    }
  end

  defp req_str(fun, map, key) do
    case Map.get(map, key) do
      value when is_binary(value) -> value
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp opt_str(fun, map, key) do
    case Map.get(map, key) do
      nil -> nil
      value when is_binary(value) -> value
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp opt_date(fun, map, key) do
    case opt_str(fun, map, key) do
      nil ->
        nil

      text ->
        if IsoDate.parse_day(text) == nil, do: raise(Shape.mismatch(fun)), else: text
    end
  end
end
