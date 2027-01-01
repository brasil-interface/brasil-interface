# Copyright 2023-2026 Pietro Bondioli
defmodule BrasilInterface.Apis.DocumentNumbers do
  @moduledoc false
  # The check digits of a CNPJ (cnpj.R7), a CPF and an NF-e key: this package does not depend on the core one.

  alias BrasilInterface.Apis.Text

  @nfe_key ~r/\A[0-9]{6}[0-9A-Z]{12}[0-9]{26}\z/

  @doc "The 14 characters of a valid CNPJ, letters included, or nil."
  @spec cnpj(term()) :: String.t() | nil
  def cnpj(value),
    do: checked(bare(value, [" ", ".", "/", "-"]), ~r/\A[0-9A-Z]{12}[0-9]{2}\z/, 2, 8)

  @doc "The 11 digits of a valid CPF, or nil. Eleven equal digits are no CPF."
  @spec cpf(term()) :: String.t() | nil
  def cpf(value),
    do: checked(bare(value, [" ", ".", "-"]), ~r/\A(?!([0-9])\1*\z)[0-9]{11}\z/, 2, 10)

  @doc "The 44 characters of a valid NF-e key of any model, or nil."
  @spec nfe_key(term()) :: String.t() | nil
  def nfe_key(value), do: checked(bare(value, [" "]), @nfe_key, 1, 8)

  @doc "Whether text is 6 digits, 12 digits or capital letters, and 26 digits (receivedInvoice.R8)."
  @spec key_shape?(String.t()) :: boolean()
  def key_shape?(text), do: Regex.match?(@nfe_key, text)

  # The value without its mask, in capital letters, or empty when it is not text or is over 256 characters (C-NORM-8).
  defp bare(value, marks) do
    if Text.over_cap?(value) do
      ""
    else
      value
      |> Text.trim()
      |> String.replace(marks, "")
      |> String.upcase(:ascii)
    end
  end

  # The text when it has this shape and its last `count` characters are the check digits of what is before each.
  defp checked(text, shape, count, cycle) do
    if Regex.match?(shape, text) and
         Enum.all?((byte_size(text) - count)..(byte_size(text) - 1), &digit?(text, &1, cycle)),
       do: text
  end

  # The mod-11 digit. The weights start at 2 on the right, and again after `cycle`.
  defp digit?(text, at, cycle) do
    total =
      text
      |> binary_part(0, at)
      |> String.to_charlist()
      |> Enum.reverse()
      |> Enum.with_index()
      |> Enum.sum_by(fn {char, index} -> (char - ?0) * (rem(index, cycle) + 2) end)

    rest = rem(total, 11)
    :binary.at(text, at) - ?0 == if(rest < 2, do: 0, else: 11 - rest)
  end
end
