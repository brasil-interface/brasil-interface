# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Camara.Deputy do
  @moduledoc "Public details of one deputy from GET /api/v2/deputados/{deputyId} (camara.R6, DEC-501)."

  alias BrasilInterface.Apis.Shape

  defstruct [
    :id,
    :name,
    :civil_name,
    :party,
    :uf,
    :legislature,
    :status,
    :email,
    :photo,
    :education,
    :birth_uf,
    :birth_city,
    :website
  ]

  @type t :: %__MODULE__{
          id: integer(),
          name: String.t(),
          civil_name: String.t(),
          party: String.t(),
          uf: String.t(),
          legislature: integer(),
          status: String.t() | nil,
          email: String.t() | nil,
          photo: String.t() | nil,
          education: String.t() | nil,
          birth_uf: String.t() | nil,
          birth_city: String.t() | nil,
          website: String.t() | nil
        }

  @max_id 9_007_199_254_740_991

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    map = Shape.object(fun, raw)
    status = Shape.nested(fun, map, "ultimoStatus")
    cabinet = opt_obj(fun, status, "gabinete")
    raw_email = Shape.optional_text(fun, status, "email")

    email =
      if raw_email == nil and cabinet != nil,
        do: Shape.optional_text(fun, cabinet, "email"),
        else: raw_email

    %__MODULE__{
      id: req_int(fun, map, "id", 1),
      name: Shape.text(fun, status, "nome"),
      civil_name: Shape.text(fun, map, "nomeCivil"),
      party: Shape.text(fun, status, "siglaPartido"),
      uf: Shape.text(fun, status, "siglaUf"),
      legislature: req_int(fun, status, "idLegislatura", 0),
      status: Shape.optional_text(fun, status, "situacao"),
      email: email,
      photo: Shape.optional_text(fun, status, "urlFoto"),
      education: Shape.optional_text(fun, map, "escolaridade"),
      birth_uf: Shape.optional_text(fun, map, "ufNascimento"),
      birth_city: Shape.optional_text(fun, map, "municipioNascimento"),
      website: Shape.optional_text(fun, map, "urlWebsite")
    }
  end

  defp req_int(fun, map, key, lo) do
    case Map.fetch(map, key) do
      {:ok, v} when is_integer(v) and v >= lo and v <= @max_id -> v
      _other -> raise Shape.mismatch(fun)
    end
  end

  defp opt_obj(fun, map, key) do
    case Map.fetch(map, key) do
      {:ok, nil} -> nil
      {:ok, v} when is_map(v) -> v
      _other -> raise Shape.mismatch(fun)
    end
  end
end
