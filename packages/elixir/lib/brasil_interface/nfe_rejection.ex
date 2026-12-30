# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.NfeRejection do
  @moduledoc """
  NF-e/NFC-e SEFAZ status and rejection codes (cStat): 3 or 4 digits (nfeRejection.R1 to nfeRejection.R3).

  `valid?/1` and `get/1` answer for the 1,113 codes of MOC 7.0 Anexo I §4.4 and in-force NTs through 2026-12-24
  (including NT 2025.002 v1.62). The space is the only separator.
  """

  alias BrasilInterface.Data.NfeRejectionNfeRejection
  alias BrasilInterface.Normalise

  defmodule Info do
    @moduledoc "The record of a cStat code: its category, official message, and optional fix guidance (nfeRejection.R3)."
    defstruct [:code, :category, :message, :fix]

    @type t :: %__MODULE__{
            code: String.t(),
            category: String.t(),
            message: String.t(),
            fix: String.t() | nil
          }
  end

  @separators " "
  @shape ~r/\A[0-9]{3,4}\z/

  @doc "Whether `value` is one of the 1,113 codes of the bundled table (nfeRejection.R2). A bad value or a newer SEFAZ code not yet in the bundled table gives `false`."
  @spec valid?(String.t()) :: boolean()
  def valid?(value), do: get(value) != nil

  @doc "The record of a code, or nil when the value is not one of the 1,113 codes in the bundled table, including a newer SEFAZ code not yet added. Never raises for its key."
  @spec get(String.t()) :: Info.t() | nil
  def get(value) do
    case Normalise.canonical("nfeRejection.get", value, @separators, @shape, "nfeRejection.R1") do
      {:ok, s} -> Enum.find_value(NfeRejectionNfeRejection.rows(), &info_of(&1, s))
      {:error, _error} -> nil
    end
  end

  defp info_of([code, category, message, fix], s) do
    if code == s,
      do: %Info{
        code: code,
        category: category,
        message: message,
        fix: fix
      }
  end
end
