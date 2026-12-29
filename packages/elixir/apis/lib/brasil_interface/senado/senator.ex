# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Senado.Senator do
  @moduledoc "Public identification details of a senator (senado.R5, senado.R6, DEC-512)."

  alias BrasilInterface.Apis.Shape

  defstruct [:code, :name, :full_name, :gender, :party, :uf, :photo_url, :page_url, :email]

  @type t :: %__MODULE__{
          code: String.t(),
          name: String.t(),
          full_name: String.t(),
          gender: String.t(),
          party: String.t() | nil,
          uf: String.t(),
          photo_url: String.t() | nil,
          page_url: String.t() | nil,
          email: String.t() | nil
        }

  @spec read(String.t(), term()) :: t()
  def read(fun, holder) do
    ip =
      fun
      |> Shape.object(holder)
      |> Map.get("IdentificacaoParlamentar")
      |> then(&Shape.object(fun, &1))

    %__MODULE__{
      code: req_str(fun, ip, "CodigoParlamentar"),
      name: req_str(fun, ip, "NomeParlamentar"),
      full_name: req_str(fun, ip, "NomeCompletoParlamentar"),
      gender: req_str(fun, ip, "SexoParlamentar"),
      party: opt_str(fun, ip, "SiglaPartidoParlamentar"),
      uf: req_str(fun, ip, "UfParlamentar"),
      photo_url: opt_str(fun, ip, "UrlFotoParlamentar"),
      page_url: opt_str(fun, ip, "UrlPaginaParlamentar"),
      email: opt_str(fun, ip, "EmailParlamentar")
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
end
