# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Court do
  @moduledoc """
  Courts by the `J.TR` code of the CNJ case number: 107 codes, with name and acronym
  (court.R1 to court.R7).
  """

  alias BrasilInterface.Data.CourtCourt
  alias BrasilInterface.Normalise

  defmodule Info do
    @moduledoc "A court or body: `branch` is the J, `court` is the TR, and `code` is both, with no separator (court.R6)."
    defstruct [:code, :branch, :court, :acronym, :name]

    @type t :: %__MODULE__{
            code: String.t(),
            branch: String.t(),
            court: String.t(),
            acronym: String.t(),
            name: String.t()
          }
  end

  @separators ".- "
  @shape ~r/\A[0-9]{3}\z/
  @rule "court.R4"

  @doc "Whether `value` is one of the 107 codes (court.R5). A bad value gives `false`."
  @spec valid?(String.t()) :: boolean()
  def valid?(value), do: get(value) != nil

  @doc "The court of a `J.TR` code, or nil when it is not one of the 107 codes (court.R6). Never raises."
  @spec get(String.t()) :: Info.t() | nil
  def get(value) do
    case Normalise.canonical("court.get", value, @separators, @shape, @rule) do
      {:ok, code} -> Enum.find_value(CourtCourt.rows(), &(hd(&1) == code && info(&1)))
      {:error, _error} -> nil
    end
  end

  @doc "The 107 courts and bodies, in ascending code order (court.R7)."
  @spec list() :: [Info.t()]
  def list, do: Enum.map(CourtCourt.rows(), &info/1)

  defp info([code, branch, court, acronym, name]),
    do: %Info{code: code, branch: branch, court: court, acronym: acronym, name: name}
end
