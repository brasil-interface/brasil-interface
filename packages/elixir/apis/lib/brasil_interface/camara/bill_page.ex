# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Camara.BillPage do
  @moduledoc "One page of legislative bills from GET /api/v2/proposicoes (camara.R7)."

  alias BrasilInterface.Apis.Shape
  alias BrasilInterface.Camara.BillSummary

  defstruct [:items, :has_more]

  @type t :: %__MODULE__{
          items: [BillSummary.t()],
          has_more: boolean()
        }

  @spec read(String.t(), map()) :: t()
  def read(fun, %{"dados" => dados, "links" => links}) do
    %__MODULE__{
      items: Shape.list(dados, fun, &BillSummary.read(fun, &1)),
      has_more: has_next?(fun, links)
    }
  end

  def read(fun, _other), do: raise(Shape.mismatch(fun))

  defp has_next?(fun, links) when is_list(links) do
    Enum.reduce(links, false, fn entry, acc ->
      case entry do
        %{"rel" => "next"} -> true
        %{"rel" => rel} when is_binary(rel) -> acc
        _other -> raise Shape.mismatch(fun)
      end
    end)
  end

  defp has_next?(fun, _other), do: raise(Shape.mismatch(fun))
end
