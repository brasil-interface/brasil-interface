# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.PixAutomatic.Id do
  @moduledoc false
  # The recurrence id, `idRec` (pixAutomatic.R1 and R2): 29 characters that say whether a retry is allowed, the ISPB of
  # the institution that created it and the day it was created.

  alias BrasilInterface.Error
  alias BrasilInterface.IsoDate
  alias BrasilInterface.Normalise

  @id ~r/\AR([RN])([0-9A-Z]{8})([0-9]{4})([0-9]{2})([0-9]{2})[0-9A-Za-z]{11}\z/

  @doc "Whether `value`, trimmed, is a well-formed recurrence id. It never raises, whatever the value."
  @spec valid?(term()) :: boolean()
  def valid?(value), do: parts(value) != nil

  @doc "What the id says: whether a retry is allowed, the ISPB and the day it was created. An id that is not valid is an error."
  @spec info(term()) :: {:ok, map()} | {:error, Error.t()}
  def info(value) do
    case parts(value) do
      {kind, ispb, created_on} ->
        {:ok, %{allows_retry: kind == "R", ispb: ispb, created_on: created_on}}

      nil ->
        function = "pixAutomatic.getRecurrenceInfo"

        {:error,
         Error.new(
           :invalid_input,
           function,
           "#{function}: not a recurrence id",
           "pixAutomatic.R1"
         )}
    end
  end

  # The kind, the ISPB and the day of a well-formed id, from the trimmed value. Nil for any other value.
  defp parts(value) do
    with text when is_binary(text) <- Normalise.bounded(value),
         [kind, ispb, year, month, day] <- Regex.run(@id, text, capture: :all_but_first),
         date = "#{year}-#{month}-#{day}",
         day_number when is_integer(day_number) <- IsoDate.parse_day(date) do
      {kind, ispb, date}
    else
      _other -> nil
    end
  end
end
