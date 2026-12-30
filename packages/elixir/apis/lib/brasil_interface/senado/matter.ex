# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Senado.Matter do
  @moduledoc "Legislative matter returned by `/dadosabertos/processo` (senado.R7)."

  alias BrasilInterface.Apis.IsoDate
  alias BrasilInterface.Apis.Shape

  @max_code 9_007_199_254_740_991

  defstruct [
    :id,
    :code,
    :identification,
    :in_progress,
    :document_type,
    :summary,
    :author,
    :presented_on,
    :current_status,
    :document
  ]

  @type t :: %__MODULE__{
          id: pos_integer(),
          code: pos_integer(),
          identification: String.t(),
          in_progress: boolean(),
          document_type: String.t() | nil,
          summary: String.t() | nil,
          author: String.t() | nil,
          presented_on: String.t() | nil,
          current_status: String.t() | nil,
          document: String.t() | nil
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    m = Shape.object(fun, raw)

    in_progress =
      case req_str(fun, m, "tramitando") do
        "Sim" -> true
        "Não" -> false
        _other -> raise Shape.mismatch(fun)
      end

    %__MODULE__{
      id: req_int(fun, m, "id"),
      code: req_int(fun, m, "codigoMateria"),
      identification: req_str(fun, m, "identificacao"),
      in_progress: in_progress,
      document_type: opt_str(fun, m, "tipoDocumento"),
      summary: opt_str(fun, m, "ementa"),
      author: opt_str(fun, m, "autoria"),
      presented_on: opt_date(fun, m, "dataApresentacao"),
      current_status: opt_str(fun, m, "situacaoAtual"),
      document: opt_str(fun, m, "urlDocumento")
    }
  end

  defp req_int(fun, map, key) do
    case Map.get(map, key) do
      value when is_integer(value) and value >= 1 and value <= @max_code -> value
      _other -> raise Shape.mismatch(fun)
    end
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
