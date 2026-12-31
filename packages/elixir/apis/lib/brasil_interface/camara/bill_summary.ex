# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Camara.BillSummary do
  @moduledoc "One legislative bill row from GET /api/v2/proposicoes (camara.R7)."

  alias BrasilInterface.Apis.Shape

  defstruct [:id, :bill_type, :type_code, :number, :year, :summary, :presented_at]

  @type t :: %__MODULE__{
          id: integer(),
          bill_type: String.t(),
          type_code: integer(),
          number: integer(),
          year: integer(),
          summary: String.t(),
          presented_at: String.t() | nil
        }

  @max_id 9_007_199_254_740_991

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    map = Shape.object(fun, raw)

    %__MODULE__{
      id: req_int(fun, map, "id", 1),
      bill_type: Shape.text(fun, map, "siglaTipo"),
      type_code: req_int(fun, map, "codTipo", 0),
      number: req_int(fun, map, "numero", 0),
      year: req_int(fun, map, "ano", 0),
      summary: Shape.text(fun, map, "ementa"),
      presented_at: Shape.optional_text(fun, map, "dataApresentacao")
    }
  end

  defp req_int(fun, map, key, lo) do
    case Map.fetch(map, key) do
      {:ok, v} when is_integer(v) and v >= lo and v <= @max_id -> v
      _other -> raise Shape.mismatch(fun)
    end
  end
end
