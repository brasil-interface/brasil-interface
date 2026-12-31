# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Camara.Bill do
  @moduledoc "Public details of one legislative bill from GET /api/v2/proposicoes/{billId} (camara.R7)."

  alias BrasilInterface.Apis.Shape

  defstruct [
    :id,
    :bill_type,
    :type_code,
    :number,
    :year,
    :summary,
    :presented_at,
    :type_description,
    :detailed_summary,
    :keywords,
    :status,
    :status_body,
    :full_text
  ]

  @type t :: %__MODULE__{
          id: integer(),
          bill_type: String.t(),
          type_code: integer(),
          number: integer(),
          year: integer(),
          summary: String.t(),
          presented_at: String.t() | nil,
          type_description: String.t() | nil,
          detailed_summary: String.t() | nil,
          keywords: String.t() | nil,
          status: String.t() | nil,
          status_body: String.t() | nil,
          full_text: String.t() | nil
        }

  @max_id 9_007_199_254_740_991

  @spec read(String.t(), map()) :: t()
  def read(fun, raw) do
    map = Shape.object(fun, raw)
    proc = opt_obj(fun, map, "statusProposicao")

    %__MODULE__{
      id: req_int(fun, map, "id", 1),
      bill_type: Shape.text(fun, map, "siglaTipo"),
      type_code: req_int(fun, map, "codTipo", 0),
      number: req_int(fun, map, "numero", 0),
      year: req_int(fun, map, "ano", 0),
      summary: Shape.text(fun, map, "ementa"),
      presented_at: Shape.optional_text(fun, map, "dataApresentacao"),
      type_description: Shape.optional_text(fun, map, "descricaoTipo"),
      detailed_summary: Shape.optional_text(fun, map, "ementaDetalhada"),
      keywords: Shape.optional_text(fun, map, "keywords"),
      status: if(proc, do: Shape.optional_text(fun, proc, "descricaoSituacao"), else: nil),
      status_body: if(proc, do: Shape.optional_text(fun, proc, "siglaOrgao"), else: nil),
      full_text: Shape.optional_text(fun, map, "urlInteiroTeor")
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
