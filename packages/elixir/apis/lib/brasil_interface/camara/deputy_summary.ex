# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Camara.DeputySummary do
  @moduledoc "One federal deputy row from GET /api/v2/deputados (camara.R5)."

  alias BrasilInterface.Apis.Shape

  defstruct [:id, :name, :party, :uf, :legislature, :photo, :email]

  @type t :: %__MODULE__{
          id: integer(),
          name: String.t(),
          party: String.t(),
          uf: String.t(),
          legislature: integer(),
          photo: String.t() | nil,
          email: String.t() | nil
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    map = Shape.object(fun, raw)

    %__MODULE__{
      id: Shape.whole(fun, map, "id", 1),
      name: Shape.text(fun, map, "nome"),
      party: Shape.text(fun, map, "siglaPartido"),
      uf: Shape.text(fun, map, "siglaUf"),
      legislature: Shape.whole(fun, map, "idLegislatura", 0),
      photo: Shape.optional_text(fun, map, "urlFoto"),
      email: Shape.optional_text(fun, map, "email")
    }
  end
end
