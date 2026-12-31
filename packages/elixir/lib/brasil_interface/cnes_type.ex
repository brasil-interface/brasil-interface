# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.CnesType do
  @moduledoc """
  CNES health facility types (tipos de unidade): 1 or 2 ASCII digits, left-zero-padded to 2 digits
  (cnesType.R1 to cnesType.R4).

  `valid?/1`, `get/1`, and `list/0` answer for the 39 codes of the Ministério da Saúde Open Data
  API (`/cnes/tipounidades`). No separators are dropped; only leading and trailing whitespace is
  trimmed.
  """

  alias BrasilInterface.Data.CnesTypeCnesType
  alias BrasilInterface.Normalise

  defmodule Info do
    @moduledoc "A CNES facility type record: canonical 2-digit code and verbatim description (cnesType.R3)."
    @enforce_keys [:code, :description]
    defstruct @enforce_keys

    @type t :: %__MODULE__{
            code: String.t(),
            description: String.t()
          }
  end

  @shape ~r/\A[0-9]{1,2}\z/

  @doc "Whether `value` is one of the 39 CNES facility type codes (cnesType.R2). Invalid or unknown values give `false`."
  @spec valid?(term()) :: boolean()
  def valid?(value), do: get(value) != nil

  @doc "The record of a CNES facility type code, or nil when R1 or R2 does not hold (cnesType.R3). Never raises for its key."
  @spec get(term()) :: Info.t() | nil
  def get(value) do
    case Normalise.canonical("cnesType.get", value, "", @shape, "cnesType.R1") do
      {:ok, raw} ->
        key = String.pad_leading(raw, 2, "0")
        Enum.find_value(CnesTypeCnesType.rows(), &match_row(&1, key))

      {:error, _error} ->
        nil
    end
  end

  @doc "All 39 CNES facility type records, in ascending `code` order (cnesType.R4)."
  @spec list() :: [Info.t()]
  def list, do: Enum.map(CnesTypeCnesType.rows(), &info/1)

  defp match_row([code, _description] = row, key) do
    if code == key, do: info(row)
  end

  defp info([code, description]), do: %Info{code: code, description: description}
end
