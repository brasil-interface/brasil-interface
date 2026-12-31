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

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    map = Shape.object(fun, raw)

    %__MODULE__{
      id: Shape.whole(fun, map, "id", 1),
      bill_type: Shape.text(fun, map, "siglaTipo"),
      type_code: Shape.whole(fun, map, "codTipo", 0),
      number: Shape.whole(fun, map, "numero", 0),
      year: Shape.whole(fun, map, "ano", 0),
      summary: Shape.text(fun, map, "ementa"),
      presented_at: Shape.optional_text(fun, map, "dataApresentacao")
    }
  end
end
